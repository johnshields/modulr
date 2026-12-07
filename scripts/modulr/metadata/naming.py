"""Filename and title conventions, read from environment variables set by
PythonRunner.swift. Unknown values fall back to the original `title_KEY_BPM`.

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
# A bracketed group such as (Haai Remix) or [Haai Remix].
_GROUP = re.compile(r"[(\[]([^()\[\]]*)[)\]]")
# Remix words that end a title flattened by the old slug names.
_KINDS = ("remix", "edit", "bootleg", "vip", "flip", "rework", "refix", "remake")
# Separators Modulr and download tags use before a remixer credit.
_REMIXER_SPLIT = re.compile(r"\s*[,;/]\s*")
_KEY_REMNANT = re.compile(r"^[a-g]$")
# Edition words between a remixer and the remix word: "HAAi Extended Remix".
EDITION_WORDS = ("extended", "original", "radio")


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


def strip_key_remnants(title, key=None):
    """Drops single letters an old slug left from a key ("f#m" became "f m"):
    two or more in a row, one after a remix word, or one matching the key.
    A lone letter otherwise stays, so "Plan B" keeps its B."""
    words = title.split()
    tail = 0
    while tail < len(words) - 1 and _KEY_REMNANT.match(words[-1 - tail].lower()):
        tail += 1
    if not tail:
        return title
    before = words[-1 - tail].lower()
    root = (normalise_musical(key) or "")[:1].lower() if key else ""
    if tail >= 2 or before in _KINDS or (tail == 1 and words[-1].lower() == root):
        return " ".join(words[:-tail])
    return title


def _key_word(word):
    return re.sub(r"[^a-z0-9]", "", word.lower())


def remix_credits(artist):
    """Credits that can be a remixer: every one after the first, split on
    commas, slashes or semicolons only, since "&" and "x" join co-artists."""
    parts = [p.strip() for p in _REMIXER_SPLIT.split(artist or "") if p.strip()]
    return [p for p in parts[1:] if p.lower() != parts[0].lower()]


def _clean_phrase(phrase):
    # "HAAi Remix / Extended Edit" keeps its first part.
    return phrase.split(" / ")[0].strip()


def _drop_echo(before, phrase):
    """Title words at the end that repeat the remixer: "man i need tobiahs"
    with "Tobiahs Remix" loses "tobiahs"."""
    named = {_key_word(w) for w in phrase.split()[:-1]}
    while len(before) > 1 and _key_word(before[-1]) in named:
        before = before[:-1]
    return before


def restore_remix(title, artist=None, known=(), album=None):
    """Puts back the bracket a flattened title lost, from the best source:
    Sockseek history ("On Hold (Jamie xx Remix)"), an album tag such as
    "Haul - Max Cooper Remix", a remixer credit already in the title
    ("careless whisper (reg schranz edit)"), the last remixer credit
    ("dreams (Gigamesh edit)"), else the remix word alone ("now u do (edit)").
    Titles with a bracket are kept."""
    from .history import lookup, parse

    words = title.split()
    if _GROUP.search(title) or len(words) < 2 or words[-1].lower() not in _KINDS:
        return title
    found = lookup(title, artist, known)
    if found:
        return re.sub(r"\s+", " ", _FEAT.sub(" ", _GENERIC_EDITION.sub("", found))).strip()
    kind, before = words[-1], words[:-1]
    # "a g cook remix remix" says remix once.
    while len(before) > 1 and before[-1].lower() == kind.lower():
        before = before[:-1]
    from_album = parse(album) if album else None
    if from_album:
        phrase = _clean_phrase(from_album[1])
        return f"{' '.join(_drop_echo(before, phrase))} ({phrase})"
    credits = remix_credits(artist)
    starts = [i for i, w in enumerate(before) if i > 0
              and any(_key_word(w) == _key_word(c.split()[0]) for c in credits)]
    if starts:
        return f"{' '.join(before[:starts[0]])} ({' '.join(before[starts[0]:])} {kind})"
    usable = [c for c in credits if c.split()[-1].lower() not in _KINDS]
    if usable:
        return f"{' '.join(before)} ({usable[-1]} {kind})"
    return f"{' '.join(before)} ({kind})"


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
        # Remix groups take the other bracket style from the key block.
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
