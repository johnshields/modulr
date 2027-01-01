"""relocate

Relinks moved files and adjusts cue and grid timings after conversion.
"""

import logging
import os
from collections import Counter

from .anlz import GRID2_TAG, GRID_TAG
from .reader import fold


def is_file_path(path):
    return bool(path) and path.startswith("/")


def extension(path):
    return os.path.splitext(path)[1].lower()


def file_type(path):
    try:
        from pyrekordbox.masterdb.models import FileType
        return FileType[extension(path).lstrip(".").upper()].value
    except (ImportError, KeyError):
        return None


def plan_relocations(relocations, known, exists=os.path.exists, type_of=file_type):
    moves, skipped = [], []
    for row in relocations:
        src, dst = row.get("from"), row.get("to")
        offset = row.get("offset_ms")
        if not is_file_path(src) or not is_file_path(dst) or fold(src) == fold(dst):
            continue
        content = known.get(fold(src))
        if content is None:
            continue
        reason = None
        if extension(src) != extension(dst) and offset is None:
            reason = "format changed"
        elif extension(src) != extension(dst) and type_of(dst) is None:
            reason = "format rekordbox does not take"
        elif fold(dst) in known:
            reason = "already in rekordbox as another track"
        elif not exists(dst):
            reason = "file missing"
        if reason:
            skipped.append({"from": src, "to": dst, "reason": reason})
        else:
            moves.append((content, src, dst, offset))
    return moves, skipped


RELOCATED_FIELDS = ("FolderPath", "OrgFolderPath", "FileNameL")
FILE_FIELDS = ("FileType", "FileSize", "BitRate", "SampleRate", "BitDepth")
# rekordbox counts cue positions in frames of 1/150 s beside the milliseconds.
CUE_FRAMES_PER_MS = 150 / 1000
GRID_TAGS = (GRID_TAG.decode(), GRID2_TAG.decode())
CUE_TAGS = ("PCOB", "PCO2")


def shift_cue(cue, offset_ms):
    cue.InMsec = round(cue.InMsec + offset_ms)
    cue.InFrame = round(cue.InMsec * CUE_FRAMES_PER_MS)
    if (cue.OutMsec or -1) > 0:
        cue.OutMsec = round(cue.OutMsec + offset_ms)
        cue.OutFrame = round(cue.OutMsec * CUE_FRAMES_PER_MS)


def shift_grid(anlz_files, offset_ms):
    changed = []
    for path, anlz in anlz_files.items():
        tags = [t for t in anlz.tags if t.type in GRID_TAGS]
        for tag in tags:
            tag.set_times([float(t) + offset_ms / 1000 for t in tag.get_times()])
        if tags:
            changed.append(path)
    return changed


def analysis_has_cues(anlz_files):
    return any(len(t.content.entries) for a in anlz_files.values() for t in a.tags if t.type in CUE_TAGS)


def audio_fields(path, bit_depths):
    from mutagen import File
    info = File(path).info
    kind = file_type(path)
    fields = {"FileType": kind, "FileSize": os.path.getsize(path),
              "BitRate": int(getattr(info, "bitrate", 0) // 1000), "SampleRate": int(info.sample_rate)}
    if kind in bit_depths:
        fields["BitDepth"] = bit_depths[kind]
    return fields


def common_bit_depths(contents):
    counts = {}
    for c in contents:
        if c.FileType and c.BitDepth:
            counts.setdefault(c.FileType, Counter())[c.BitDepth] += 1
    return {kind: tally.most_common(1)[0][0] for kind, tally in counts.items()}


def relocate(db, moves, known, bit_depths=None, details=None):
    """Stage database moves and cue offsets. Analysis files change only after commit."""
    relocated, skipped = [], []
    for content, src, dst, offset in moves:
        before = {f: getattr(content, f, None) for f in RELOCATED_FIELDS + FILE_FIELDS}
        try:
            if offset is not None and analysis_has_cues(db.read_anlz_files(content.ID)):
                skipped.append({"from": src, "to": dst, "reason": "cues stored in the analysis files"})
                continue
            db.update_content_path(content, dst, save=False, check_path=True, commit=False)
            if offset is not None:
                for field, value in audio_fields(dst, bit_depths or {}).items():
                    setattr(content, field, value)
        except Exception as exc:
            logging.getLogger(__name__).debug("Could not relocate track", exc_info=True)
            for field, value in before.items():
                setattr(content, field, value)
            skipped.append({"from": src, "to": dst, "reason": f"could not relocate: {exc}"})
            continue
        if offset is not None:
            for cue in db.get_cue(ContentID=content.ID):
                shift_cue(cue, offset)
        if details is not None:
            details.fill(content, dst, old_path=src)
        known.pop(fold(src), None)
        known[fold(dst)] = content
        relocated.append({"from": src, "to": dst})
    return relocated, skipped


def save_analysis(db, moves, relocated):
    done = {fold(r["from"]) for r in relocated}
    notes = []
    for content, src, dst, offset in moves:
        if fold(src) not in done:
            continue
        try:
            db.update_content_path(content, dst, save=True, check_path=False, commit=False)
        except Exception as exc:
            logging.getLogger(__name__).debug("Could not update analysis path", exc_info=True)
            notes.append({"from": src, "to": dst, "note": f"analysis files kept the old path: {exc}"})
            continue
        if offset is None:
            continue
        try:
            files = db.read_anlz_files(content.ID)
            for path in shift_grid(files, offset):
                files[path].save(path)
        except Exception as exc:
            logging.getLogger(__name__).debug("Could not shift beat grid", exc_info=True)
            notes.append({"from": src, "to": dst, "note": f"beatgrid not shifted: {exc}"})
    return notes


def remap(paths, relocated):
    if paths is None or not relocated:
        return paths
    moved = {fold(r["from"]): r["to"] for r in relocated}
    return [moved.get(fold(p), p) for p in paths]
