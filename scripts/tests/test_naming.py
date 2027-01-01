"""test_naming

Checks title formatting and artist credits.
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.metadata.naming import (
    Settings,
    apply_case,
    artist_list,
    bpm_text,
    bpm_value,
    build_stem,
    case_keeping,
    clean_title,
    credited_names,
    filename_artist,
    key_label,
    readable_title,
    restore_remix,
    safe,
    settings,
    strip_decorations,
    strip_key_remnants,
)


def build(fmt, title="Lifetime (Haai Remix)", artist="Romy", key="F", bpm=127, **kw):
    return build_stem(Settings(name_format=fmt, **kw), "lifetime-haai-remix", title, artist, key, bpm)


class SettingsTests(unittest.TestCase):
    def test_default_remix_and_key_brackets(self):
        s = settings({})
        self.assertEqual(s, Settings())
        stem = build_stem(s, "lifetime-remix", "Lifetime [Remix]", "Romy", "F", 127)
        self.assertEqual(stem, "lifetime (remix) [F, 127]")

    def test_saved_slug_format(self):
        s = settings({"MODULR_NAME_FORMAT": "slug_key_bpm"})
        self.assertEqual(build(s.name_format), "lifetime-haai-remix_F_127")

    def test_unknown_values_fall_back(self):
        s = settings({"MODULR_NAME_FORMAT": "nope", "MODULR_NAME_CASE": "upper"})
        self.assertEqual((s.name_format, s.case), ("title_key_bpm", "upper"))


class FormatTests(unittest.TestCase):
    def test_artist_list(self):
        for raw, expected in [
            ("1991/Pirapus", "1991, Pirapus"),
            ("Blue Foundation/Zeds Dead", "Blue Foundation, Zeds Dead"),
            ("Disclosure feat. London Grammar", "Disclosure, London Grammar"),
            ("A feat B", "A, B"),
            ("A (feat. B)", "A, B"),
            ("A [FEAT B]", "A, B"),
            ("A {feat B}", "A, B"),
            ("A { feat. B & C }", "A, B, C"),
            ("A {ft. B} {featuring C}", "A, B, C"),
            ("PARISI & Fred again..", "PARISI, Fred again.."),
            ("A + B vs. C X D", "A, B, C, D"),
            ("A x B × C VS D", "A, B, C, D"),
            ("A versus B B2B C w/ D", "A, B, C, D"),
            ("Lil Nas X, X Ambassadors", "Lil Nas X, X Ambassadors"),
            ("A+B", "A+B"),
            ("Florence and the Machine", "Florence and the Machine"),
            ("R&B", "R&B"),
            ("A (ft. B); C/D", "A, B, C, D"),
            ("A [featuring B]", "A, B"),
            ("AC/DC / Guest", "AC/DC, Guest"),
            ("Little Feat", "Little Feat"),
            ("David Guetta, Kid Cudi, Cerulo", "David Guetta, Kid Cudi, Cerulo"),
        ]:
            with self.subTest(raw=raw):
                self.assertEqual(artist_list(raw), expected)
                self.assertEqual(artist_list(expected), expected)

    def test_every_format(self):
        kw = {"case": "as_tagged"}
        self.assertEqual(build("title", **kw), "Lifetime (Haai Remix)")
        self.assertEqual(build("title_key_bpm", **kw), "Lifetime (Haai Remix) [F, 127]")
        self.assertEqual(build("artist_title", **kw), "Romy - Lifetime (Haai Remix)")
        self.assertEqual(build("artist_title_key_bpm", **kw), "Romy - Lifetime (Haai Remix) [F, 127]")

    def test_round_brackets_swap_the_remix_group(self):
        self.assertEqual(build("title_key_bpm", case="as_tagged", brackets="round"),
                         "Lifetime [Haai Remix] (F, 127)")
        self.assertEqual(build("title_key_bpm", title="Lifetime [Haai Remix]", case="as_tagged"),
                         "Lifetime (Haai Remix) [F, 127]")

    def test_plain_formats_keep_tagged_brackets(self):
        self.assertEqual(build("title", title="Lifetime [Haai Remix]", case="as_tagged", brackets="round"),
                         "Lifetime [Haai Remix]")

    def test_reads_back_swapped_style(self):
        self.assertEqual(readable_title("Romy - Lifetime [Haai Remix] (F, 127)", "Romy"), "Lifetime [Haai Remix]")

    def test_no_key_gives_plain_form(self):
        self.assertEqual(build("title_key_bpm", key=None, bpm=None, case="as_tagged"), "Lifetime (Haai Remix)")
        self.assertEqual(build("slug_key_bpm", key=None, bpm=None), "lifetime-haai-remix")

    def test_missing_artist_drops_prefix(self):
        self.assertEqual(build("artist_title", artist="", case="as_tagged"), "Lifetime (Haai Remix)")

    def test_remixer_not_repeated_in_artist(self):
        self.assertEqual(filename_artist("Romy, Haai", "Lifetime (Haai Remix)"), "Romy")
        self.assertEqual(filename_artist("Haai", "Lifetime (Haai Remix)"), "Haai")

    def test_copy_number_sits_before_key(self):
        stem = build_stem(Settings(name_format="title_key_bpm", case="as_tagged"), "", "Lifetime", "", "F", 127, copy=2)
        self.assertEqual(stem, "Lifetime (2) [F, 127]")
        stem = build_stem(Settings(name_format="slug_key_bpm"), "lifetime", "", "", "F", 127, copy=2)
        self.assertEqual(stem, "lifetime-2_F_127")

    def test_unsafe_characters(self):
        self.assertEqual(safe("AC/DC: Live "), "AC-DC- Live")


class FlattenedTitleTests(unittest.TestCase):
    def test_key_remnants(self):
        self.assertEqual(strip_key_remnants("cant stop loving you f f", "F#m"), "cant stop loving you")
        self.assertEqual(strip_key_remnants("b0nkers baird remix c", "Dbm"), "b0nkers baird remix")
        self.assertEqual(strip_key_remnants("come with me f", "F#m"), "come with me")
        self.assertEqual(strip_key_remnants("plan b", "Am"), "plan b")

    def test_restore_remix_sources(self):
        known = [("On Hold", "Jamie xx Remix")]
        self.assertEqual(restore_remix("on hold jamie remix", "The xx", known), "On Hold (Jamie xx Remix)")
        self.assertEqual(restore_remix("lights out haai remix", "Romy, HAAi"), "lights out (haai remix)")
        self.assertEqual(restore_remix("careless whisper reg schranz edit", "South East Players, REG"),
                         "careless whisper (reg schranz edit)")
        self.assertEqual(restore_remix("dreams edit", "Fleetwood, Gigamesh"), "dreams (Gigamesh edit)")
        self.assertEqual(restore_remix("haul remix", "Christian Löffler", album="Haul - Max Cooper Remix"),
                         "haul (Max Cooper Remix)")
        self.assertEqual(restore_remix("man i need tobiahs remix", "Olivia Dean", album="Man I Need (Tobiahs Remix)"),
                         "man i need (Tobiahs Remix)")
        self.assertEqual(restore_remix("thats all i ask remix", "Nina Simone", album="Thats All I Ask - HAAi Remix / Extended Edit"),
                         "thats all i ask (HAAi Remix)")
        self.assertEqual(restore_remix("adagio for strings seto edit", "Tiesto"), "adagio for strings seto (edit)")
        self.assertEqual(restore_remix("let it happen (soulwax remix)", "Tame Impala"), "let it happen (soulwax remix)")
        self.assertEqual(restore_remix("never come back", "Caribou"), "never come back")

    def test_mix_counts_as_a_remix_word(self):
        self.assertEqual(restore_remix("serendipity mas mix", "Kolsch"), "serendipity (mas mix)")
        self.assertEqual(restore_remix("insomnia epic mix", "Faithless, Sister Bliss"), "insomnia (epic mix)")
        self.assertEqual(restore_remix("silence average citizens dub", "Delerium, Average Citizens"),
                         "silence (average citizens dub)")

    def test_repeated_remix_word_is_said_once(self):
        self.assertEqual(restore_remix("so hot a g cook remix remix", "Caroline Polachek, A. G. Cook Remix"),
                         "so hot (a g cook remix)")

    def test_co_artists_are_not_remixers(self):
        self.assertEqual(restore_remix("for a feeling caldas theordem edit", "Camelphat X ARTBAT"),
                         "for a feeling caldas theordem (edit)")
        self.assertEqual(restore_remix("cant stop loving you test333 remix", "KI/KI"), "cant stop loving you test333 (remix)")
        self.assertEqual(restore_remix("so hot remix", "Caroline Polachek, A. G. Cook Remix"), "so hot (remix)")

    def test_history_titles_drop_featuring(self):
        self.assertEqual(restore_remix("lights out haai remix", "Romy", [("Lights Out (feat. Fred again..)", "HAAi Remix")]),
                         "Lights Out (HAAi Remix)")


class ArtistCaseTests(unittest.TestCase):
    def test_credited_spelling_survives_any_case(self):
        names = credited_names("Rüfüs Du Sol, Hans Zimmer", "always time (hans zimmer remix)")
        self.assertEqual(case_keeping("always time (hans zimmer remix)", "lower", names), "always time (Hans Zimmer remix)")
        self.assertEqual(case_keeping("lights out (haai remix)", "title", credited_names("Romy, HAAi")),
                         "Lights Out (HAAi Remix)")

    def test_history_remixer_with_capitals_is_kept(self):
        self.assertIn("Jamie xx", credited_names("The xx", "On Hold (Jamie xx Remix)"))
        self.assertNotIn("jamie xx", credited_names("The xx", "on hold (jamie xx remix)"))

    def test_follow_case_lowercases_everything(self):
        s = Settings(name_format="title_key_bpm", case="lower", artist_case="follow")
        self.assertEqual(build_stem(s, "", "On Hold (Jamie xx Remix)", "The xx", "Cm", 128), "on hold (jamie xx remix) [Cm, 128]")

    def test_artist_format_keeps_artist(self):
        s = Settings(name_format="artist_title", case="lower")
        self.assertEqual(build_stem(s, "", "lights out (haai remix)", "Romy, HAAi"), "Romy - lights out (HAAi remix)")


class RemixerTests(unittest.TestCase):
    def test_edition_words_never_reach_the_artist(self):
        from modulr.metadata.tags import TagIO
        self.assertEqual(TagIO._remixer_name("Escalate (HAAi Extended Remix)"), "HAAi")
        self.assertEqual(TagIO._remixer_name("X (CLUB 909 Remix)"), "CLUB 909")
        self.assertEqual(TagIO._remixer_name("X (Original Mix)"), "")


class BpmTests(unittest.TestCase):
    def test_decimals_kept_whole_tempos_stay_whole(self):
        self.assertEqual([bpm_text(v) for v in (128, 128.0, "127.50", 127.25, 127.456)],
                         ["128", "128", "127.5", "127.25", "127.46"])
        self.assertIsNone(bpm_value("fast"))

    def test_decimal_names_build_and_read_back(self):
        self.assertEqual(build("slug_key_bpm", bpm=127.5), "lifetime-haai-remix_F_127.5")
        self.assertEqual(build("title_key_bpm", bpm=127.5, case="as_tagged"), "Lifetime (Haai Remix) [F, 127.5]")
        for stem in ("Lifetime_F_127.5", "Lifetime [F, 127.25]"):
            self.assertEqual(strip_decorations(stem), "Lifetime", stem)


class CaseTests(unittest.TestCase):
    def test_cases(self):
        text = "lifetime (haai remix) don't"
        self.assertEqual(apply_case(text, "upper"), "LIFETIME (HAAI REMIX) DON'T")
        self.assertEqual(apply_case(text, "title"), "Lifetime (Haai Remix) Don't")
        self.assertEqual(apply_case(text, "sentence"), "Lifetime (haai remix) don't")
        self.assertEqual(apply_case("Lifetime", "lower"), "lifetime")
        self.assertEqual(apply_case("LiFe", "as_tagged"), "LiFe")

    def test_case_never_touches_key(self):
        self.assertEqual(build("title_key_bpm", key="Am", case="upper", artist_case="follow"),
                         "LIFETIME (HAAI REMIX) [Am, 127]")
        self.assertEqual(build("slug_key_bpm", key="Am", case="upper"), "LIFETIME-HAAI-REMIX_Am_127")


class KeyTests(unittest.TestCase):
    def test_notations(self):
        self.assertEqual(key_label("Am", "musical"), "Am")
        self.assertEqual(key_label("Am", "camelot"), "8A")
        self.assertEqual(key_label("C", "open_key"), "1d")
        self.assertEqual(key_label("Am", "open_key"), "1m")
        self.assertEqual(key_label("B", "open_key"), "6d")
        self.assertEqual(key_label("8A", "musical"), "Am")


class ReadingTests(unittest.TestCase):
    def test_strips_every_style(self):
        for stem in ("Lifetime_F_127", "Lifetime_8A_127", "Lifetime [F, 127]", "Lifetime (1m, 127)",
                     "Lifetime (F 127)", "Lifetime [F, 127]_F_127"):
            self.assertEqual(strip_decorations(stem), "Lifetime", stem)

    def test_keeps_remix_bracket(self):
        self.assertEqual(strip_decorations("Lifetime (Haai Remix) [F, 127]"), "Lifetime (Haai Remix)")

    def test_readable_title(self):
        self.assertEqual(readable_title("Romy - Lifetime (Haai Remix) [F, 127]", "Romy"), "Lifetime (Haai Remix)")
        self.assertEqual(readable_title("comic-strip_E_140"), "comic strip")
        self.assertEqual(readable_title("004_comic-strip_E_140"), "comic strip")
        self.assertEqual(readable_title("Lifetime (Original Mix)"), "Lifetime")
        self.assertEqual(readable_title("Lifetime feat. Fred (Haai Remix)"), "Lifetime (Haai Remix)")
        self.assertEqual(readable_title("Lifetime (feat. Fred) (Haai Remix)"), "Lifetime (Haai Remix)")
        self.assertEqual(readable_title("Other - Lifetime", "Romy"), "Other - Lifetime")

    def test_switching_formats_never_stacks(self):
        s = Settings(name_format="title_key_bpm", case="title")
        first = build_stem(s, "", readable_title("lifetime_F_127"), "", "F", 127)
        again = build_stem(s, "", readable_title(first), "", "F", 127)
        self.assertEqual((first, again), ("Lifetime [F, 127]", "Lifetime [F, 127]"))

    def test_clean_title_tag(self):
        self.assertEqual(clean_title("Romy - Lifetime (Haai Remix) [F, 127]", "Romy", "title"),
                         "Lifetime (Haai Remix)")


if __name__ == "__main__":
    unittest.main()
