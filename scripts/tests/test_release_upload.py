import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))
import release_upload


class ReleaseUploadTests(unittest.TestCase):
    def setUp(self):
        self.dmg = Path(__file__)
        self.empty = {"assets": []}
        self.asset = {"name": self.dmg.name, "state": "uploaded", "size": self.dmg.stat().st_size,
                      "digest": "sha256:expected"}
        self.complete = {"assets": [self.asset]}

    @patch("release_upload.transfer")
    @patch("release_upload.draft")
    def test_existing_verified_asset_is_reused(self, draft, transfer):
        draft.return_value = self.complete
        release_upload.upload("v1.0", self.dmg, "expected")
        transfer.assert_not_called()

    @patch("release_upload.transfer")
    @patch("release_upload.draft")
    def test_mismatch_preserves_existing_asset(self, draft, transfer):
        draft.return_value = self.complete
        with self.assertRaisesRegex(SystemExit, "Cannot verify"):
            release_upload.upload("v1.0", self.dmg, "different")
        transfer.assert_not_called()

    @patch("release_upload.time.sleep")
    @patch("release_upload.transfer")
    @patch("release_upload.draft")
    def test_timeout_retries_and_checks_remote_digest(self, draft, transfer, sleep):
        draft.side_effect = [self.empty, self.empty, self.empty, self.complete]
        transfer.side_effect = ["408", "201"]
        release_upload.upload("v1.0", self.dmg, "expected")
        self.assertEqual(transfer.call_count, 2)
        sleep.assert_called_once_with(2)

    @patch("release_upload.time.sleep")
    @patch("release_upload.transfer", return_value="000")
    @patch("release_upload.draft")
    def test_repeated_stalls_stop_with_draft_intact(self, draft, transfer, sleep):
        draft.return_value = self.empty
        with self.assertRaisesRegex(SystemExit, "Upload not verified"):
            release_upload.upload("v1.0", self.dmg, "expected")
        self.assertEqual(transfer.call_count, release_upload.ATTEMPTS)
        self.assertEqual([call.args[0] for call in sleep.call_args_list], [2, 4, 8])

    @patch("release_upload.subprocess.run")
    @patch("release_upload.subprocess.check_output", return_value=b"example")
    def test_rate_and_stall_limits(self, _, run):
        release = {"uploadUrl": "https://uploads.github.com/repos/example/app/releases/1/assets{?name}",
                   "assets": []}
        with patch.dict(os.environ, {}, clear=True):
            release_upload.transfer(release, self.dmg)
        command = run.call_args.args[0]
        self.assertEqual(command[command.index("--limit-rate") + 1], "1400K")
        self.assertEqual(command[command.index("--speed-time") + 1], "60")
        self.assertNotIn("Bearer", " ".join(command))
