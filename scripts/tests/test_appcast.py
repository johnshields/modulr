"""test_appcast

Checks the update feed against one Sparkle signed.
"""

import base64
import importlib.util
import os
import re
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))
import appcast

PUBLISHED = (Path(__file__).with_name("fixtures") / "appcast_1_0_29.xml").read_bytes()
BODY = PUBLISHED[:PUBLISHED.index(b"<!-- sparkle-signatures:")]
MARKDOWN = BODY.replace(b'sparkle:format="plain-text"', b'sparkle:format="markdown"')
NOTES = re.search(rb"<!\[CDATA\[(.*)\]\]>", BODY, re.DOTALL).group(1).decode()
URL = "https://github.com/johnshields/modulr/releases/download/v1.0.29/Modulr-1.0.29.dmg"
LENGTH, SIGNATURE = 253946368, re.search(rb'edSignature="([^"]+)"', BODY).group(1).decode()
DATE = datetime(2027, 1, 2, 10, 28, 52, tzinfo=timezone(timedelta(hours=11)))
HAS_CRYPTOGRAPHY = importlib.util.find_spec("cryptography") is not None


def item(**changes):
    values = {"version": "1.0.29", "minimum": "14.0", "archs": "arm64", "notes": NOTES, "url": URL,
              "length": LENGTH, "dmg_signature": SIGNATURE, "date": DATE}
    return appcast.item(**{**values, **changes})


class ItemTests(unittest.TestCase):
    def test_the_feed_matches_sparkles_apart_from_the_notes_format(self):
        self.assertEqual(item(), MARKDOWN)

    def test_a_whole_number_macos_version_gains_a_minor(self):
        self.assertEqual(item(minimum="14"), MARKDOWN)

    def test_a_universal_build_has_no_hardware_requirement(self):
        self.assertNotIn(b"hardwareRequirements", item(archs="x86_64 arm64"))

    def test_notes_cannot_close_the_cdata_block(self):
        feed = item(notes="a ]]> b")
        self.assertEqual(feed.count(b"]]></description>"), 1)
        self.assertIn(b"a ]]]]><![CDATA[> b", feed)


@unittest.skipUnless(HAS_CRYPTOGRAPHY, "needs cryptography")
class SigningTests(unittest.TestCase):
    def setUp(self):
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
        from cryptography.hazmat.primitives.serialization import (
            Encoding,
            NoEncryption,
            PrivateFormat,
            PublicFormat,
        )

        self.key = Ed25519PrivateKey.generate()
        self.seed = base64.b64encode(
            self.key.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())).decode()
        public = base64.b64encode(self.key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode()
        real = appcast.plist_value
        self.stand_in = patch.object(
            appcast, "plist_value", lambda key: public if key == "SUPublicEDKey" else real(key))

    def test_the_published_feed_verifies_with_the_apps_key(self):
        self.assertEqual(appcast.verify_feed(PUBLISHED), (LENGTH, SIGNATURE.encode()))

    def test_a_changed_published_feed_is_refused(self):
        from cryptography.exceptions import InvalidSignature

        with self.assertRaises(InvalidSignature):
            appcast.verify_feed(PUBLISHED.replace(b"1.0.29", b"1.0.30", 1))

    def test_a_key_for_another_app_is_refused(self):
        with self.assertRaises(SystemExit):
            appcast.private_key(self.seed)

    def test_a_signed_feed_and_dmg_verify(self):
        dmg = b"disk image"
        with self.stand_in:
            key = appcast.private_key(self.seed)
            feed = appcast.signed(item(length=len(dmg), dmg_signature=appcast.signature(key, dmg)), key)
            appcast.verify(feed, dmg)
            with self.assertRaises(SystemExit):
                appcast.verify(feed, dmg + b"!")


if __name__ == "__main__":
    unittest.main()
