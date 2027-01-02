"""appcast

Builds and signs the Sparkle update feed for a release.
"""

import argparse
import base64
import os
import re
import sys
from datetime import datetime
from email.utils import format_datetime
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

from config import load_config

RUN_SCRIPT = Path(__file__).with_name("run.sh")
KEY_ENV = "SPARKLE_PRIVATE_KEY"
SEED_BYTES = 32
WARNING = (
    "<!-- sparkle-sign-warning:\n"
    "IMPORTANT: This file was signed by Sparkle. Any modifications to this file requires re-signing this file "
    "with generate_appcast or sign_update! The signed signature will be embedded at the end of this file.\n"
    "-->"
)
_SIGNATURES = re.compile(rb"<!-- sparkle-signatures:\nedSignature: (\S+)\nlength: (\d+)\n-->\n$")
_ENCLOSURE = re.compile(rb'<enclosure [^>]*length="(\d+)"[^>]*sparkle:edSignature="([^"]+)"')


def plist_value(key):
    found = re.search(rf"<key>{key}</key><string>([^<]+)</string>", RUN_SCRIPT.read_text())
    if not found:
        raise SystemExit(f"No {key} in {RUN_SCRIPT.name}.")
    return found.group(1)


def public_key():
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    return Ed25519PublicKey.from_public_bytes(base64.b64decode(plist_value("SUPublicEDKey")))


def private_key(encoded):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

    seed = base64.b64decode(encoded.strip())
    if len(seed) != SEED_BYTES:
        raise SystemExit(f"{KEY_ENV} is not a Sparkle key exported with generate_keys -x.")
    key = Ed25519PrivateKey.from_private_bytes(seed)
    if key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw) != base64.b64decode(plist_value("SUPublicEDKey")):
        raise SystemExit(f"{KEY_ENV} does not match the app's SUPublicEDKey.")
    return key


def signature(key, data):
    return base64.b64encode(key.sign(data)).decode()


def item(version, minimum, archs, notes, url, length, dmg_signature, date):
    config = load_config()
    if "." not in minimum:
        minimum += ".0"
    hardware = "" if "x86_64" in archs.split() else (
        "            <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>\n"
    )
    text = notes.replace("\r\n", "\n").rstrip("\n") + "\n"
    return (
        f'<?xml version="1.0" standalone="yes"?>{WARNING}'
        '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">\n'
        "    <channel>\n"
        f"        <title>{escape(config['name'])}</title>\n"
        f"        <sparkle:bundleIdentifier>{plist_value('CFBundleIdentifier')}</sparkle:bundleIdentifier>\n"
        "        <item>\n"
        f"            <title>{version}</title>\n"
        f"            <pubDate>{format_datetime(date)}</pubDate>\n"
        f"            <sparkle:version>{version}</sparkle:version>\n"
        f"            <sparkle:shortVersionString>{version}</sparkle:shortVersionString>\n"
        f"            <sparkle:minimumSystemVersion>{minimum}</sparkle:minimumSystemVersion>\n"
        f"{hardware}"
        f'            <description sparkle:format="plain-text"><![CDATA[{text.replace("]]>", "]]]]><![CDATA[>")}]]></description>\n'
        f'            <enclosure url={quoteattr(url)} length="{length}" type="application/octet-stream" '
        f'sparkle:edSignature="{dmg_signature}"></enclosure>\n'
        "        </item>\n"
        "    </channel>\n"
        "</rss>"
    ).encode()


def signed(feed, key):
    return feed + f"<!-- sparkle-signatures:\nedSignature: {signature(key, feed)}\nlength: {len(feed)}\n-->\n".encode()


def verify_feed(feed):
    tail = _SIGNATURES.search(feed)
    enclosure = _ENCLOSURE.search(feed)
    if not tail or not enclosure or int(tail.group(2)) != tail.start():
        raise SystemExit("The feed has no Sparkle signatures.")
    public_key().verify(base64.b64decode(tail.group(1)), feed[:tail.start()])
    return int(enclosure.group(1)), enclosure.group(2)


def verify(feed, dmg):
    length, dmg_signature = verify_feed(feed)
    if length != len(dmg):
        raise SystemExit("The feed's length does not match the DMG.")
    public_key().verify(base64.b64decode(dmg_signature), dmg)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("dmg", type=Path)
    parser.add_argument("notes", type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--macos", required=True)
    parser.add_argument("--archs", required=True)
    parser.add_argument("--url-prefix", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    key = private_key(os.environ.get(KEY_ENV, ""))
    dmg = args.dmg.read_bytes()
    feed = signed(item(
        args.tag.removeprefix("v"), args.macos, args.archs, args.notes.read_text(),
        args.url_prefix + args.dmg.name, len(dmg), signature(key, dmg), datetime.now().astimezone(),
    ), key)
    verify(feed, dmg)
    args.output.write_bytes(feed)
    print(_SIGNATURES.search(feed).group(1).decode(), file=sys.stderr)


if __name__ == "__main__":
    main()
