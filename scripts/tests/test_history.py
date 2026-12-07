"""Pure-function tests for modulr.metadata.history.
Run from project root:  python3 -m unittest scripts.tests.test_history
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.metadata.history import lookup, parse


class ParseTests(unittest.TestCase):
    def test_query_and_file_name_forms(self):
        self.assertEqual(parse("The xx - On Hold - Jamie xx Remix"), ("On Hold", "Jamie xx Remix"))
        self.assertEqual(parse("01. Spectrum (Say My Name) (Calvin Harris Extended Mix).mp3"),
                         ("Spectrum (Say My Name)", "Calvin Harris Extended Mix"))
        self.assertEqual(parse("DJ Seinfeld - Now U Do - Edit"), ("Now U Do", "Edit"))
        self.assertEqual(parse("Haul - Max Cooper Remix"), ("Haul", "Max Cooper Remix"))

    def test_no_remix_is_none(self):
        self.assertIsNone(parse("Caribou - Never Come Back"))
        self.assertIsNone(parse("Spectrum (Say My Name).mp3"))


class LookupTests(unittest.TestCase):
    known = [("On Hold", "Jamie xx Remix"), ("I Remember", "Luciid Edit"), ("I Remember", "Dankz Sguzr Edit")]

    def test_flattened_title_matches_its_original(self):
        self.assertEqual(lookup("on hold jamie remix", "The xx", self.known), "On Hold (Jamie xx Remix)")

    def test_several_versions_need_the_artist_to_pick_one(self):
        self.assertIsNone(lookup("i remember edit", "Deadmau5, Kaskade", self.known))
        self.assertEqual(lookup("i remember edit", "Deadmau5, Kaskade, Luciid", self.known),
                         "I Remember (Luciid Edit)")

    def test_unknown_title_is_none(self):
        self.assertIsNone(lookup("other song remix", "X", self.known))


if __name__ == "__main__":
    unittest.main()
