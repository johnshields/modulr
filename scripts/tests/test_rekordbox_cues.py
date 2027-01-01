"""Pure-function tests for modulr.rekordbox.cues (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_cues
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.cues import DEFAULT_PAD_PALETTE, MEMORY, apply, place, plan, valid
from modulr.rekordbox.reader import fold

A, B = "/m/a.mp3", "/m/b.mp3"
PAD_A, PAD_B = 1, 2


class FakeContent:
    def __init__(self, cid):
        self.ID, self.UUID = cid, f"uuid-{cid}"


class FakeCue:
    def __init__(self, kind, ms, out_ms=-1, palette=0):
        self.Kind, self.InMsec, self.InFrame = kind, ms, ms * 150 // 1000
        self.OutMsec, self.OutFrame, self.ActiveLoop = out_ms, 0, 1 if out_ms > 0 else 0
        self.ColorTableIndex = palette


class FakeDb:
    def __init__(self, cues):
        self.cues = {cid: list(found) for cid, found in cues.items()}

    def get_cue(self, ContentID):
        return list(self.cues.get(ContentID, []))

    def delete(self, cue):
        for found in self.cues.values():
            if cue in found:
                found.remove(cue)

    def make(self, db, content, kind, ms):
        cue = FakeCue(kind, 0)
        place(cue, ms)
        self.cues.setdefault(content.ID, []).append(cue)
        return cue

    def marks(self, cid):
        return sorted((c.Kind, c.InMsec) for c in self.cues.get(cid, []))


class PlanTests(unittest.TestCase):
    def test_drops_malformed_cues(self):
        rows = [{"kind": PAD_A, "ms": 1000}, {"kind": 4, "ms": 5}, {"kind": PAD_B, "ms": -1},
                {"kind": "1", "ms": 5}, {"ms": 5}]
        self.assertEqual(valid(rows), [(PAD_A, 1000)])

    def test_files_rekordbox_lacks_wait(self):
        known = {fold(A): FakeContent("1")}
        jobs, waiting = plan([{"path": "/M/A.MP3", "set": [{"kind": PAD_A, "ms": 10}]},
                              {"path": B, "clear": [{"kind": PAD_A, "ms": 0}]}], known, fold)
        self.assertEqual([(j[0], j[1].ID, j[2], j[3]) for j in jobs], [("/M/A.MP3", "1", [(PAD_A, 10)], [])])
        self.assertEqual(waiting, [B])


class ApplyTests(unittest.TestCase):
    def test_imported_loops_and_pad_colour_survive_sync_and_reimport(self):
        db = FakeDb({})
        edits = [{"path": A, "set": [
            {"kind": PAD_A, "ms": 1000, "end": 3000, "color": 21},
            {"kind": MEMORY, "ms": 500, "end": 2500},
        ]}]
        jobs, _ = plan(edits, {fold(A): FakeContent("1")}, fold)
        for _ in range(2):
            apply(db, jobs, make=db.make)
        hot, memory = db.cues["1"]
        self.assertEqual((hot.OutMsec, hot.OutFrame, hot.ColorTableIndex), (3000, 450, 21))
        self.assertEqual((memory.OutMsec, memory.OutFrame), (2500, 375))

    def run_edit(self, db, to_set=(), to_clear=()):
        return apply(db, [(A, FakeContent("1"), list(to_set), list(to_clear))], make=db.make)

    def test_new_hot_cue_and_memory_cue(self):
        db = FakeDb({})
        self.assertEqual(self.run_edit(db, [(PAD_A, 2000), (MEMORY, 500)]), [A])
        self.assertEqual(db.marks("1"), [(MEMORY, 500), (PAD_A, 2000)])
        self.assertEqual(db.cues["1"][0].InFrame, 300)

    def test_frames_are_whole_and_rounded_down(self):
        cue = FakeCue(PAD_A, 0)
        place(cue, 13267)
        self.assertEqual(cue.InFrame, 1990)
        place(cue, 19)
        self.assertEqual(cue.InFrame, 2)

    def test_a_set_pad_takes_its_own_color_whatever_it_had(self):
        held = FakeCue(PAD_A, 1000, palette=21)
        db = FakeDb({"1": [held]})
        self.run_edit(db, [(PAD_A, 4000), (PAD_B, 500), (MEMORY, 700)])
        colors = {c.Kind: c.ColorTableIndex for c in db.cues["1"]}
        self.assertEqual(colors, {PAD_A: DEFAULT_PAD_PALETTE[PAD_A], PAD_B: DEFAULT_PAD_PALETTE[PAD_B], MEMORY: 0})

    def test_setting_a_held_pad_moves_it_and_drops_its_loop(self):
        loop = FakeCue(PAD_A, 1000, out_ms=3000)
        db = FakeDb({"1": [loop, FakeCue(PAD_A, 9000)]})
        self.run_edit(db, [(PAD_A, 4000)])
        self.assertEqual(db.marks("1"), [(PAD_A, 4000)])
        self.assertEqual((loop.OutMsec, loop.OutFrame, loop.ActiveLoop), (-1, 0, 0))

    def test_memory_cue_at_the_same_place_is_not_doubled(self):
        db = FakeDb({"1": [FakeCue(MEMORY, 500)]})
        self.run_edit(db, [(MEMORY, 500), (MEMORY, 700)])
        self.assertEqual(db.marks("1"), [(MEMORY, 500), (MEMORY, 700)])

    def test_clear_takes_the_pad_or_the_memory_cue_at_that_place(self):
        db = FakeDb({"1": [FakeCue(PAD_A, 100), FakeCue(PAD_B, 200), FakeCue(MEMORY, 300), FakeCue(MEMORY, 400)]})
        self.run_edit(db, to_clear=[(PAD_A, 0), (MEMORY, 300)])
        self.assertEqual(db.marks("1"), [(MEMORY, 400), (PAD_B, 200)])

    def test_clear_then_set_in_one_edit(self):
        db = FakeDb({"1": [FakeCue(PAD_A, 100)]})
        self.run_edit(db, [(PAD_A, 900)], [(PAD_A, 0)])
        self.assertEqual(db.marks("1"), [(PAD_A, 900)])

    def test_other_tracks_are_untouched(self):
        other = FakeCue(PAD_A, 100)
        db = FakeDb({"2": [other]})
        self.run_edit(db, [(PAD_A, 900)])
        self.assertEqual(db.cues["2"], [other])


if __name__ == "__main__":
    unittest.main()
