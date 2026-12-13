"""Cues set in Modulr, written into rekordbox's cue table.

An edit names a file and the cues to set and clear on it. A hot cue is a pad
(kinds 1-3 and 5-9 for A-H) and replaces whatever held that pad; a memory
cue (kind 0) is known by its position. Files rekordbox does not have are
left waiting for a later sync.
"""
from collections import Counter
from uuid import uuid4

MEMORY = 0
HOT_KINDS = (1, 2, 3, 5, 6, 7, 8, 9)
# rekordbox counts a cue's position in whole frames of 1/150 s beside the milliseconds.
CUE_FRAMES_PER_SECOND = 150
MS_PER_SECOND = 1000
# A plain cue has no loop end.
NO_LOOP_MS = -1
# Colour fields as rekordbox writes them: a hot cue's colour is a palette
# index beside a fixed Color, a memory cue has neither.
HOT_COLOUR, MEMORY_COLOUR, NO_PALETTE_INDEX = 255, -1, 0
# Palette index rekordbox gives each pad, for a library with no hot cue on that pad to copy.
DEFAULT_PAD_PALETTE = {1: 43, 2: 8, 3: 23, 5: 60, 6: 19, 7: 38, 8: 1, 9: 32}


def valid(cues):
    """[(kind, ms)] for the well-formed cues of a set or clear list."""
    out = []
    for cue in cues or []:
        kind, ms = cue.get("kind"), cue.get("ms")
        if isinstance(kind, int) and isinstance(ms, int) and ms >= 0 and (kind == MEMORY or kind in HOT_KINDS):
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
        jobs.append((path, content, valid(edit.get("set")), valid(edit.get("clear"))))
    return jobs, waiting


def place(cue, ms):
    """Puts a cue at ms as a plain cue, dropping any loop it carried."""
    cue.InMsec = ms
    cue.InFrame = ms * CUE_FRAMES_PER_SECOND // MS_PER_SECOND
    cue.OutMsec = NO_LOOP_MS
    cue.OutFrame = 0
    cue.ActiveLoop = 0


def pad_palette(cues):
    """{pad kind: palette index}: what the library's hot cues mostly use on
    each pad, with rekordbox's own choice for a pad none of them is on."""
    seen = {}
    for cue in cues:
        if cue.Kind in HOT_KINDS and cue.ColorTableIndex:
            seen.setdefault(cue.Kind, Counter())[cue.ColorTableIndex] += 1
    palette = dict(DEFAULT_PAD_PALETTE)
    palette.update({kind: counts.most_common(1)[0][0] for kind, counts in seen.items()})
    return palette


def new_cue(db, content, kind, ms, palette):
    """A new cue row for content, filled the way rekordbox fills a plain cue."""
    from pyrekordbox.masterdb.models import DjmdCue
    hot = kind != MEMORY
    cue = DjmdCue.create(
        ID=str(db.generate_unused_id(DjmdCue)), UUID=str(uuid4()),
        ContentID=str(content.ID), ContentUUID=content.UUID, Kind=kind,
        InMpegFrame=0, InMpegAbs=0, OutMpegFrame=0, OutMpegAbs=0,
        Color=HOT_COLOUR if hot else MEMORY_COLOUR,
        ColorTableIndex=palette.get(kind, NO_PALETTE_INDEX) if hot else NO_PALETTE_INDEX,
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
    if make is None and any(to_set for _, _, to_set, _ in jobs):
        palette = pad_palette(db.get_cue())
        make = lambda db, content, kind, ms: new_cue(db, content, kind, ms, palette)  # noqa: E731
    written = []
    for path, content, to_set, to_clear in jobs:
        cues = list(db.get_cue(ContentID=content.ID))
        for kind, ms in to_clear:
            for cue in [c for c in cues if matches(c, kind, ms)]:
                db.delete(cue)
                cues.remove(cue)
        for kind, ms in to_set:
            held = [c for c in cues if matches(c, kind, ms)]
            if not held:
                cues.append(make(db, content, kind, ms))
                continue
            place(held[0], ms)
            for extra in held[1:]:
                db.delete(extra)
                cues.remove(extra)
        written.append(path)
    return written
