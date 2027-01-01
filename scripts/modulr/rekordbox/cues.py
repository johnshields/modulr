"""Cues set in Modulr, written into rekordbox's cue table.

An edit names a file and the cues to set and clear on it. A hot cue is a pad
(kinds 1-3 and 5-9 for A-H) and replaces whatever held that pad; a memory
cue (kind 0) is known by its position. Files rekordbox does not have are
left waiting for a later sync.
"""
from uuid import uuid4

from .reader import PALETTE_SIZE

MEMORY = 0
HOT_KINDS = (1, 2, 3, 5, 6, 7, 8, 9)
# rekordbox counts a cue's position in whole frames of 1/150 s beside the milliseconds.
CUE_FRAMES_PER_SECOND = 150
MS_PER_SECOND = 1000
# A plain cue has no loop end.
NO_LOOP_MS = -1
# Color fields as rekordbox writes them: a hot cue's color is a palette
# index beside a fixed Color, a memory cue has neither.
HOT_COLOR, MEMORY_COLOR, NO_PALETTE_INDEX = 255, -1, 0
# Palette index rekordbox gives each pad.
DEFAULT_PAD_PALETTE = {1: 43, 2: 8, 3: 23, 5: 60, 6: 19, 7: 38, 8: 1, 9: 32}


def valid(cues, details=False):
    """Valid cue slots, optionally carrying loop ends and palette indices."""
    out = []
    for cue in cues or []:
        kind, ms = cue.get("kind"), cue.get("ms")
        if isinstance(kind, int) and isinstance(ms, int) and ms >= 0 and (kind == MEMORY or kind in HOT_KINDS):
            end, color = cue.get("end"), cue.get("color")
            if not isinstance(end, int) or end <= ms:
                end = None
            if kind == MEMORY or not isinstance(color, int) or not 1 <= color <= PALETTE_SIZE:
                color = None
            if details and (end is not None or color is not None):
                out.append((kind, ms, end, color))
            else:
                out.append((kind, ms))
    return out


def plan(edits, known, fold):
    """(jobs, waiting). A job is (path, rekordbox entry, cues to set, cues to
    clear); waiting lists the files rekordbox does not have."""
    jobs, waiting = [], []
    for edit in edits or []:
        path = edit.get("path")
        if not path:
            continue
        content = known.get(fold(path))
        if content is None:
            waiting.append(path)
            continue
        jobs.append((path, content, valid(edit.get("set"), details=True), valid(edit.get("clear"))))
    return jobs, waiting


def place(cue, ms):
    """Puts a cue at ms as a plain cue in its pad's color, dropping any loop it carried."""
    cue.ColorTableIndex = DEFAULT_PAD_PALETTE.get(cue.Kind, NO_PALETTE_INDEX)
    cue.InMsec = ms
    cue.InFrame = ms * CUE_FRAMES_PER_SECOND // MS_PER_SECOND
    cue.OutMsec = NO_LOOP_MS
    cue.OutFrame = 0
    cue.ActiveLoop = 0


def new_cue(db, content, kind, ms):
    """A new cue row for content, filled the way rekordbox fills a plain cue."""
    from pyrekordbox.masterdb.models import DjmdCue
    hot = kind != MEMORY
    cue = DjmdCue.create(
        ID=str(db.generate_unused_id(DjmdCue)), UUID=str(uuid4()),
        ContentID=str(content.ID), ContentUUID=content.UUID, Kind=kind,
        InMpegFrame=0, InMpegAbs=0, OutMpegFrame=0, OutMpegAbs=0,
        Color=HOT_COLOR if hot else MEMORY_COLOR,
        ColorTableIndex=NO_PALETTE_INDEX,
        Comment="", BeatLoopSize=0, CueMicrosec=0,
    )
    place(cue, ms)
    db.add(cue)
    # Flushed so the next new cue's id is checked against this one.
    db.flush()
    return cue


def matches(cue, kind, ms):
    """A hot cue is its pad; a memory cue is its position."""
    return cue.Kind == kind and (kind != MEMORY or cue.InMsec == ms)


def apply(db, jobs, make=None):
    """Clears, then sets, each job's cues. Returns the paths written."""
    make = make or new_cue
    written = []
    for path, content, to_set, to_clear in jobs:
        cues = list(db.get_cue(ContentID=content.ID))
        for kind, ms in to_clear:
            for cue in [c for c in cues if matches(c, kind, ms)]:
                db.delete(cue)
                cues.remove(cue)
        for kind, ms, *details in to_set:
            held = [c for c in cues if matches(c, kind, ms)]
            if held:
                cue = held[0]
                place(cue, ms)
            else:
                cue = make(db, content, kind, ms)
                cues.append(cue)
            if details:
                end, color = details
                if end is not None:
                    cue.OutMsec = end
                    cue.OutFrame = end * CUE_FRAMES_PER_SECOND // MS_PER_SECOND
                if color is not None:
                    cue.ColorTableIndex = color
            for extra in held[1:]:
                db.delete(extra)
                cues.remove(extra)
        written.append(path)
    return written
