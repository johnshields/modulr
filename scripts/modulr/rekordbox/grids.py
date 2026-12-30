"""Beat grids edited in Modulr, written into rekordbox's analysis files.

A grid is a list of single-tempo runs, [[first beat in seconds, bpm, beats,
the first beat's place in its bar (1-4)], ...], and replaces the .DAT file's
PQTZ tag whole. The .EXT file's extended grid (PQT2) holds two anchor beats
and per-beat bytes rekordbox does not document; its anchors follow a grid
that only moved, and it is left as rekordbox made it otherwise.
"""
import os
import struct

from .backup import BACKUP_DIR, backup_analysis
from .usb import ANLZ_MAGIC, TAG_HEADER, contents, grid, tags

GRID_TAG, GRID2_TAG = b"PQTZ", b"PQT2"
GRID_FLAGS = 0x80000
BEATS_PER_BAR = 4
TEMPO_SCALE = 100
MS_PER_SECOND = 1000
FILE_LENGTH_AT = 8
# Where the two anchor beats' times sit in the extended grid tag.
GRID2_ANCHOR_TIMES = (28, 36)
DAT, EXT = "DAT", "EXT"


def tag(kind, header, body=b""):
    size = TAG_HEADER + len(header)
    return kind + struct.pack(">II", size, size + len(body)) + header + body


def beats(runs):
    """(place in the bar, tempo x100, milliseconds) of every beat in a grid of single-tempo runs."""
    for start, bpm, count, bar_beat in runs:
        for i in range(int(count)):
            yield ((int(bar_beat) - 1 + i) % BEATS_PER_BAR + 1, round(bpm * TEMPO_SCALE),
                   round((start + i * 60 / bpm) * MS_PER_SECOND))


def grid_tag(runs):
    rows = list(beats(runs))
    return tag(GRID_TAG, struct.pack(">III", 0, GRID_FLAGS, len(rows)),
               b"".join(struct.pack(">HHI", *row) for row in rows))


def valid(runs):
    """The grid's well-formed runs, or [] when any run is not."""
    out = []
    for run in runs or []:
        if not isinstance(run, (list, tuple)) or len(run) != 4:
            return []
        start, bpm, count, bar_beat = run
        if not all(isinstance(v, (int, float)) for v in run):
            return []
        if start < 0 or bpm <= 0 or int(count) < 1 or not 1 <= int(bar_beat) <= BEATS_PER_BAR:
            return []
        out.append([float(start), float(bpm), int(count), int(bar_beat)])
    return out


def plan(edits, known, fold, share_dir, exists=os.path.exists):
    """(jobs, waiting). A job is (path, rekordbox entry, runs, the entry's .DAT
    file); waiting lists the files rekordbox has no analysis for."""
    jobs, waiting = [], []
    for edit in edits or []:
        path, runs = edit.get("path"), valid(edit.get("grid"))
        if not path or not runs:
            continue
        content = known.get(fold(path))
        relative = (getattr(content, "AnalysisDataPath", None) or "").lstrip("/")
        dat = os.path.join(share_dir, relative)
        if content is None or not relative or not exists(dat):
            waiting.append(path)
            continue
        jobs.append((path, content, runs, dat))
    return jobs, waiting


def retimed(jobs):
    """(entry, tempo x100) for each job whose one-tempo grid differs from the entry's BPM."""
    out = []
    for _, content, runs, _ in jobs:
        tempo = round(runs[0][1] * TEMPO_SCALE)
        if len(runs) == 1 and tempo != getattr(content, "BPM", None):
            out.append((content, tempo))
    return out


def with_tag(data, kind, new):
    """The analysis file with its first `kind` tag replaced by `new`, or `new`
    added when it has none; None when the file cannot be read."""
    found = list(tags(data))
    if not found:
        return None
    first, last = found[0][1], found[-1][3]
    pieces, placed = [], False
    for tag_kind, start, _, end in found:
        if tag_kind == kind and not placed:
            pieces.append(new)
            placed = True
        else:
            pieces.append(data[start:end])
    if not placed:
        pieces.append(new)
    body = b"".join(pieces) + data[last:]
    head = bytearray(data[:first])
    struct.pack_into(">I", head, FILE_LENGTH_AT, len(head) + len(body))
    return bytes(head) + body


def moved_by(old, new):
    """Milliseconds the grid moved by when that is all that changed, else None."""
    if len(old) != len(new) or not old:
        return None
    shifts = {round((n[0] - o[0]) * MS_PER_SECOND) for o, n in zip(old, new)}
    same = all(o[1:] == n[1:] for o, n in zip(old, new))
    return shifts.pop() if same and len(shifts) == 1 else None


def with_anchors_moved(data, shift_ms):
    """The .EXT file with its extended grid's anchor beats moved, or None when it has none."""
    for kind, start, _, end in tags(data):
        if kind != GRID2_TAG or end - start < max(GRID2_ANCHOR_TIMES) + 4:
            continue
        out = bytearray(data)
        for at in GRID2_ANCHOR_TIMES:
            time, = struct.unpack_from(">I", out, start + at)
            struct.pack_into(">I", out, start + at, max(0, time + shift_ms))
        return bytes(out)
    return None


def replace(path, data):
    """Writes the file whole, so a failed write never leaves half a grid."""
    partial = path + ".modulr"
    with open(partial, "wb") as f:
        f.write(data)
    os.replace(partial, path)


def files(dat, runs):
    """{path: new bytes} for one track's analysis files, and a note when the
    extended grid could not follow."""
    data = contents(dat)
    out = {}
    fresh = with_tag(data, GRID_TAG, grid_tag(runs)) if data[:4] == ANLZ_MAGIC else None
    if fresh is None:
        return out, "analysis file could not be read"
    out[dat] = fresh
    ext = dat[:-len(DAT)] + EXT
    extended = contents(ext)
    if not any(kind == GRID2_TAG for kind, *_ in tags(extended)):
        return out, None
    shift = moved_by(grid(data), [[round(r[0], 3)] + r[1:] for r in runs])
    if shift is None:
        return out, "extended grid left as rekordbox made it"
    moved = with_anchors_moved(extended, shift)
    if moved is not None:
        out[ext] = moved
    return out, None


def write(jobs, share_dir, backup_dir=BACKUP_DIR):
    """Writes each job's grid, backing the files up first. Returns the paths
    written and a note for each grid that could not go in whole."""
    written, notes, planned = [], [], []
    for path, _, runs, dat in jobs:
        changed, note = files(dat, runs)
        if note:
            notes.append({"path": path, "note": note})
        if changed:
            planned.append((path, changed))
    if planned:
        backup_analysis([p for _, changed in planned for p in changed], share_dir, backup_dir)
    for path, changed in planned:
        try:
            for target, data in changed.items():
                replace(target, data)
        except OSError as exc:
            notes.append({"path": path, "note": f"beat grid not written: {exc}"})
            continue
        written.append(path)
    return written, notes
