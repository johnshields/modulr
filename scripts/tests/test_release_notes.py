"""Release notes are built from pull request titles and their release notes sections.
Run from project root:  python3 -m unittest scripts.tests.test_release_notes
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))
import release_notes


class NumbersTests(unittest.TestCase):
    def test_numbers_come_oldest_first_and_skip_plain_commits(self):
        subjects = ["fix: a thing (#75)", "no number here", "Add a thing (#74)"]
        self.assertEqual(release_notes.numbers(subjects), [74, 75])


class NotesTests(unittest.TestCase):
    def test_section_bullets_are_grouped_by_their_prefix(self):
        body = "Intro\n\n## Release notes\n- New: record the mix\n- Fixed: dead meters\n- shorter waveforms\n\n## Testing\n- ran it"
        self.assertEqual(
            release_notes.notes([{"title": "anything", "body": body}]),
            "## New\n- Record the mix\n\n## Fixed\n- Dead meters\n\n## Changed\n- Shorter waveforms",
        )

    def test_title_is_used_without_a_section(self):
        self.assertEqual(
            release_notes.notes([{"title": "fix: keep the note to one line", "body": "## Changes\n- x"}]),
            "## Fixed\n- Keep the note to one line",
        )

    def test_a_plain_title_takes_its_heading_from_the_branch(self):
        pulls = [
            {"title": "Keep stacked waveforms narrow", "body": "", "headRefName": "fix/stacked-height"},
            {"title": "Record the mix", "body": "", "headRefName": "feat/record"},
            {"title": "Shorter waveforms", "body": "", "headRefName": "refactor/waves"},
        ]
        self.assertEqual(
            release_notes.notes(pulls),
            "## New\n- Record the mix\n\n## Fixed\n- Keep stacked waveforms narrow\n\n## Changed\n- Shorter waveforms",
        )

    def test_a_plain_title_on_a_housekeeping_branch_is_left_out(self):
        pulls = [{"title": "Tidy the release script", "body": "", "headRefName": "chore/release-tidy"}]
        self.assertEqual(release_notes.notes(pulls), "")

    def test_housekeeping_titles_are_left_out(self):
        pulls = [{"title": "release: v1.0.3", "body": ""}, {"title": "ci: skip a build", "body": None}]
        self.assertEqual(release_notes.notes(pulls), "")

    def test_an_empty_section_says_nothing_even_with_a_title(self):
        body = "## Release notes\n\n## Testing\n- ran it"
        self.assertEqual(release_notes.notes([{"title": "Add a thing", "body": body}]), "")


class LongLinesTests(unittest.TestCase):
    def test_only_bullets_past_the_limit_are_named(self):
        short = "x" * release_notes.LINE_LIMIT
        long = "y" * (release_notes.LINE_LIMIT + 1)
        markdown = f"## New\n- {short}\n\n## Fixed\n- {long}"
        self.assertEqual(release_notes.long_lines(markdown), [long])


if __name__ == "__main__":
    unittest.main()
