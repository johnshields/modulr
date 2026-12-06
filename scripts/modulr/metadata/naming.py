"""Filename and title conventions the user picks in Modulr.

Settings arrive as environment variables set by PythonRunner.swift, so every
analyze.py call uses them without extra arguments. Unknown or missing
values fall back to the defaults, which reproduce the original
`title_KEY_BPM` slug names.

  MODULR_NAME_FORMAT   slug_key_bpm | title | title_key_bpm | artist_title | artist_title_key_bpm
  MODULR_KEY_NOTATION  musical | camelot | open_key
  MODULR_NAME_CASE     lower | upper | title | sentence | as_tagged
  MODULR_KEY_BRACKETS  square | round   (remix groups take the other style)
  MODULR_TITLE_TAG     filename | clean
"""
import os
import re
from dataclasses import dataclass

from ..theory.constants import CAMELOT_TO_MUSICAL
from ..theory.keys import normalise_musical

FORMATS = ("slug_key_bpm", "title", "title_key_bpm", "artist_title", "artist_title_key_bpm")
KEY_NOTATIONS = ("musical", "camelot", "open_key")
CASES = ("lower", "upper", "title", "sentence", "as_tagged")
BRACKETS = {"square": ("[", "]"), "round": ("(", ")")}
TITLE_TAGS = ("filename", "clean")

# Any key a Modulr name may carry: musical (E, F#m, Bbm), Camelot (8A) or Open Key (1d).
_KEY = r"(?:[A-G][#b]?m?|\d{1,2}[ABabmd])"
_BPM = r"\d{2,3}(?:\.\d{1,2})?"
_DECORATIONS = (
    re.compile(rf"_{_KEY}_{_BPM}$"),
    re.compile(rf"\s*[\[(]{_KEY},?\s+{_BPM}[\])]$"),
)
_NNN = re.compile(r"^\d{2,3}[_\s-]+")
_ARTIST_DASH = re.compile(r"\s[-–—]\s")
_UNSAFE = re.compile(r'[/:\\\x00-\x1f"<>|?*]')
_GENERIC_EDITION = re.compile(
    r"\s*[\[(](?:original|extended|radio|club|album|single)\s+(?:mix|version|edit)[\])]", re.IGNORECASE)
# "(feat. X)" whole, or a bare "feat. X" up to the next bracket, so "(Haai Remix)" survives.
_FEAT = re.compile(r"\s*[\[(](?:feat|ft|featuring)\b[^\])]*[\])]|\s+(?:feat|ft|featuring)\b\.?[^\[(]*",
                   re.IGNORECASE)


@dataclass(frozen=True)
class Settings:
    name_format: str = FORMATS[0]
    key_notation: str = KEY_NOTATIONS[0]
    case: str = CASES[0]
    brackets: str = "square"
    title_tag: str = TITLE_TAGS[0]

    @property
    def has_key(self):
        return self.name_format.endswith("key_bpm")

    @property
    def is_slug(self):
        return self.name_format == "slug_key_bpm"

    @property
    def has_artist(self):
        return self.name_format.startswith("artist_")


def _pick(env, name, allowed, default):
    value = (env.get(name) or "").strip()
    return value if value in allowed else default


def settings(env=None):
    env = os.environ if env is None else env
    d = Settings()
    return Settings(
        name_format=_pick(env, "MODULR_NAME_FORMAT", FORMATS, d.name_format),
        key_notation=_pick(env, "MODULR_KEY_NOTATION", KEY_NOTATIONS, d.key_notation),
        case=_pick(env, "MODULR_NAME_CASE", CASES, d.case),
        brackets=_pick(env, "MODULR_KEY_BRACKETS", BRACKETS, d.brackets),
        title_tag=_pick(env, "MODULR_TITLE_TAG", TITLE_TAGS, d.title_tag),
    )


# BPM

def bpm_value(raw):
    """A BPM from a tag or rekordbox: a whole number when it is one, else
    up to two decimals (127.5). None when it is not a number."""
    try:
        value = round(float(raw), 2)
    except (TypeError, ValueError):
        return None
    return int(value) if value.is_integer() else value


def bpm_text(bpm):
    """BPM as written in tags and names: 128, 127.5, 127.25."""
    value = bpm_value(bpm)
    return "" if value is None else str(value)


# Keys

_MUSICAL_TO_CAMELOT = {v: k for k, v in CAMELOT_TO_MUSICAL.items()}


def key_label(key, notation):
    """The key in the chosen notation. Tags stay musical; only names change."""
    musical = normalise_musical(key) or key
    camelot = _MUSICAL_TO_CAMELOT.get(musical)
    if notation == "musical" or camelot is None:
        return musical
    if notation == "camelot":
        return camelot
    # Open Key: Camelot 8B (C major) is 1d; minor A becomes m, major B becomes d.
    number, letter = int(camelot[:-1]), camelot[-1]
    return f"{(number - 8) % 12 + 1}{'m' if letter == 'A' else 'd'}"


# Case

def _cap(word):
    return word[:1].upper() + word[1:].lower() if word else word


def apply_case(text, case):
    if case == "lower":
        return text.lower()
    if case == "upper":
        return text.upper()
    if case == "title":
        # Capitalise after a space, hyphen, bracket or slash, so "(haai remix)" reads "(Haai Remix)".
        return re.sub(r"[^\s\-\[(/]+", lambda m: _cap(m.group(0)), text)
    if case == "sentence":
        lowered = text.lower()
        return re.sub(r"[a-z]", lambda m: m.group(0).upper(), lowered, count=1)
    return text


# Reading existing names

def strip_decorations(stem):
    """Drop trailing key/BPM blocks in any style Modulr writes, however many."""
    while True:
        new = stem
        for pattern in _DECORATIONS:
            new = pattern.sub("", new)
        new = new.rstrip()
        if new == stem:
            return stem
        stem = new


def readable_title(raw, artist=None):
    """Display title from a tag or filename stem: no key/BPM, track number,
    artist prefix, generic edition or featuring clause. A slug from the old
    format comes back with spaces; its original capitals are not known."""
    text = strip_decorations((raw or "").strip())
    text = _NNN.sub("", text)
    halves = _ARTIST_DASH.split(text, maxsplit=1)
    if len(halves) == 2 and (not artist or halves[0].strip().lower() == artist.strip().lower()):
        text = halves[1]
    if " " not in text and re.search(r"[-_]", text):
        text = re.sub(r"[-_]+", " ", text)
    text = _GENERIC_EDITION.sub("", text)
    text = _FEAT.sub(" ", text)
    return re.sub(r"\s+", " ", text).strip()


def filename_artist(artist, title):
    """Artist for the filename: credits already named in the title's remix
    bracket are left out, so "A, Haai" with "(Haai Remix)" reads "A"."""
    if not artist:
        return ""
    in_title = title.lower()
    names = [a.strip() for a in artist.split(",")]
    kept = [a for a in names if a and f"{a.lower()} " not in in_title]
    return ", ".join(kept or names)


# Building names

_GROUP = re.compile(r"[(\[]([^()\[\]]*)[)\]]")


def swap_groups(text, left, right):
    """Every bracketed group, e.g. (Haai Remix) or [Haai Remix], in one style."""
    return _GROUP.sub(lambda m: f"{left}{m.group(1)}{right}", text)


def safe(text):
    """Characters macOS Finder or rekordbox exports choke on become hyphens."""
    text = _UNSAFE.sub("-", text)
    return re.sub(r"\s+", " ", text).strip(" .")


def build_stem(s, slug_title, title, artist, key=None, bpm=None, copy=None):
    """The filename stem in the chosen format. `slug_title` feeds the slug
    format, `title` and `artist` the readable ones. `copy` numbers a name
    that clashes with another file. Without key or BPM the format is used
    without its key/BPM block, which is what Reset Names produces."""
    with_key = s.has_key and key and bpm
    label = key_label(key, s.key_notation) if with_key else None
    if s.is_slug:
        stem = apply_case(slug_title, s.case if s.case != "as_tagged" else "lower")
        if copy:
            stem = f"{stem}-{copy}"
        return f"{stem}_{label}_{bpm_text(bpm)}" if with_key else stem
    stem = apply_case(title, s.case)
    if with_key:
        # Remix and version groups take the other bracket style, so they never look like the key block.
        stem = swap_groups(stem, *BRACKETS["round" if s.brackets == "square" else "square"])
    who = filename_artist(artist, title) if s.has_artist else ""
    if who:
        stem = f"{apply_case(who, s.case)} - {stem}"
    if copy:
        stem = f"{stem} ({copy})"
    if with_key:
        left, right = BRACKETS[s.brackets]
        stem = f"{stem} {left}{label}, {bpm_text(bpm)}{right}"
    return safe(stem)


def clean_title(stem, artist, case):
    """Title tag for the "clean" option: the readable title in the chosen case."""
    return apply_case(readable_title(stem, artist), case)
