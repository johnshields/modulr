"""Original track names from Sockseek's download history, for titles the old
slug names flattened ("on hold jamie remix" was "On Hold (Jamie xx Remix)").
Read-only; Modulr's own database is never written here.
"""
import os
import re
import sqlite3

from .files import slug

DEFAULT_DB = os.path.expanduser("~/Library/Application Support/Modulr/modulr.sqlite")
REMIX_KINDS = ("remix", "edit", "bootleg", "vip", "flip", "rework", "refix", "remake", "mix")
_AUDIO_EXT = re.compile(r"\.(mp3|flac|wav|aiff?|m4a|ogg|opus)$", re.IGNORECASE)
_TRACK_NO = re.compile(r"^\d{1,3}[.\s-]+")
_LAST_GROUP = re.compile(r"\s*[(\[]([^()\[\]]+)[)\]]\s*$")


def parse(query):
    """(title, remix phrase) from a Sockseek query or file name such as
    "The xx - On Hold - Jamie xx Remix" or "Spectrum (Calvin Harris Extended Mix).mp3".
    None when it names no remix or edit."""
    text = _TRACK_NO.sub("", _AUDIO_EXT.sub("", (query or "").strip()))
    parts = [p.strip() for p in text.split(" - ") if p.strip()]
    if len(parts) >= 3:
        title, phrase = parts[1], " - ".join(parts[2:])
    else:
        rest = parts[-1] if parts else ""
        group = _LAST_GROUP.search(rest)
        if group:
            title, phrase = rest[:group.start()].strip(), group.group(1).strip()
        elif len(parts) == 2:
            # Album style "Haul - Max Cooper Remix".
            title, phrase = parts
        else:
            return None
    if not title or phrase.split()[-1].lower() not in REMIX_KINDS:
        return None
    return title, phrase


def entries(db_path=DEFAULT_DB):
    """Every parsed (title, phrase) in the history, or [] without a database."""
    if not os.path.exists(db_path):
        return []
    try:
        con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
        try:
            rows = con.execute("SELECT query FROM sockseek_downloads WHERE deleted_at IS NULL").fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return []
    return [hit for (query,) in rows if (hit := parse(query))]


def _is_subsequence(short, long):
    it = iter(long)
    return all(token in it for token in short)


def lookup(title, artist, known):
    """The original "Title (Phrase)" for a flattened title, from `known`
    entries. A match must start and end like the title and contain all its
    words in order; when several differ, the artist credits must single one
    out, otherwise None."""
    words = slug(title).split("-")
    if len(words) < 2:
        return None
    matches = set()
    for entry_title, phrase in known:
        tokens = slug(f"{entry_title} {phrase}").split("-")
        if tokens[0] == words[0] and tokens[-1] == words[-1] and _is_subsequence(words, tokens):
            matches.add((entry_title, phrase))
    if len(matches) > 1 and artist:
        credits = set(slug(artist).split("-"))
        matches = {m for m in matches if set(slug(m[1]).split("-")) & credits}
    if len(matches) != 1:
        return None
    entry_title, phrase = matches.pop()
    return f"{entry_title} ({phrase})"
