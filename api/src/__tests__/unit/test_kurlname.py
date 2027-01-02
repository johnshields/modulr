"""test_kurlname

Checks generated playlist names.
"""

import os
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir, os.pardir))

from utils.kurlname import _nouns, generate, playlist_name


class GenerateTests(unittest.TestCase):
    def test_is_an_adjective_then_a_music_noun(self):
        nouns = set(_nouns())
        for _ in range(50):
            adjective, noun = generate().split("-")
            self.assertTrue(adjective.isalpha())
            self.assertIn(noun, nouns)

    def test_two_calls_are_very_likely_different(self):
        self.assertGreater(len({generate() for _ in range(20)}), 1)

    def test_falls_back_to_a_coolname_slug_when_faker_music_is_unavailable(self):
        with patch("utils.kurlname._nouns", return_value=()):
            self.assertEqual(len(generate().split("-")), 2)

    def test_playlist_name_is_lowercase_with_an_underscore(self):
        with patch("utils.kurlname.generate", return_value="daring-bassoon"):
            self.assertEqual(playlist_name(), "daring_bassoon")


class NounTests(unittest.TestCase):
    def test_are_unique_lowercase_letters(self):
        nouns = _nouns()
        self.assertEqual(len(nouns), len(set(nouns)))
        self.assertTrue(all(w.isascii() and w.isalpha() and w.islower() for w in nouns))

    def test_are_a_large_pool(self):
        self.assertGreater(len(_nouns()), 500)

    def test_exclude_the_stoplist(self):
        self.assertFalse({"leona", "marfa", "raison", "sambal"} & set(_nouns()))


if __name__ == "__main__":
    unittest.main()
