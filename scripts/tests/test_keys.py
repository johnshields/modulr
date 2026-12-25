"""Pure-function tests for modulr.theory.keys.normalize_musical + musical_to_pc_mode.
Run from project root:  python3 -m unittest scripts.tests.test_keys
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.theory.keys import musical_to_pc_mode, normalize_musical


class NormalizeMusicalTests(unittest.TestCase):
    def test_camelot_to_musical(self):
        self.assertEqual(normalize_musical("8A"), "Am")
        self.assertEqual(normalize_musical("8B"), "C")
        self.assertEqual(normalize_musical("11A"), "F#m")
        self.assertEqual(normalize_musical("10b"), "D")

    def test_lowercase_min_suffix(self):
        self.assertEqual(normalize_musical("emin"), "Em")
        self.assertEqual(normalize_musical("a min"), "Am")
        self.assertEqual(normalize_musical("c#min"), "Dbm")

    def test_word_minor(self):
        self.assertEqual(normalize_musical("C# minor"), "Dbm")
        self.assertEqual(normalize_musical("Bb minor"), "Bbm")
        self.assertEqual(normalize_musical("a moll"), "Am")

    def test_sharps_fold_to_flats(self):
        self.assertEqual(normalize_musical("C#"), "Db")
        self.assertEqual(normalize_musical("D#m"), "Ebm")
        self.assertEqual(normalize_musical("G#"), "Ab")
        self.assertEqual(normalize_musical("F#m"), "F#m")

    def test_already_canonical(self):
        for label in ("C", "F#", "Bbm", "Em", "Db"):
            self.assertEqual(normalize_musical(label), label)

    def test_major_suffix_dropped(self):
        self.assertEqual(normalize_musical("Cmaj"), "C")
        self.assertEqual(normalize_musical("Ebmaj"), "Eb")

    def test_empty_or_none(self):
        self.assertIsNone(normalize_musical(""))
        self.assertIsNone(normalize_musical(None))

    def test_garbage_returns_input(self):
        self.assertEqual(normalize_musical("xyz"), "xyz")


class MusicalToPcModeTests(unittest.TestCase):
    def test_known_keys(self):
        self.assertEqual(musical_to_pc_mode("C"), (0, 1))
        self.assertEqual(musical_to_pc_mode("Cm"), (0, 0))
        self.assertEqual(musical_to_pc_mode("F#m"), (6, 0))
        self.assertEqual(musical_to_pc_mode("Bb"), (10, 1))

    def test_unmapped_raises(self):
        with self.assertRaises(ValueError):
            musical_to_pc_mode("Xyz")


if __name__ == "__main__":
    unittest.main()
