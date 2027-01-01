"""naming

Formats track titles, artist credits and filenames.
"""

import os
import re
from dataclasses import dataclass

from ..theory.constants import CAMELOT_TO_MUSICAL
from ..theory.keys import normalize_musical

FORMATS = ("title_key_bpm", "title", "slug_key_bpm", "artist_title", "artist_title_key_bpm")
KEY_NOTATIONS = ("musical", "camelot", "open_key")
CASES = ("lower", "upper", "title", "sentence", "as_tagged")
BRACKETS = {"square": ("[", "]"), "round": ("(", ")")}
TITLE_TAGS = ("filename", "clean")
ARTIST_CASES = ("credited", "follow")

KEY = r"(?:[A-G][#b]?m?|\d{1,2}[ABabmd])"
BPM = r"\d{2,3}(?:\.\d{1,2})?"
_DECORATIONS = (
    re.compile(rf"_{KEY}_{BPM}$"),
    re.compile(rf"\s*[\[(]{KEY},?\s+{BPM}[\])]$"),
)
_NNN = re.compile(r"^\d{2,3}[_\s-]+")
ARTIST_DASH = re.compile(r"\s[-–—]\s")
_UNSAFE = re.compile(r'[/:\\\x00-\x1f"<>|?*]')
_GENERIC_EDITION = re.compile(
    r"\s*[\[(](?:original|extended|radio|club|album|single)\s+(?:mix|version|edit)[\])]", re.IGNORECASE)
_FEAT = re.compile(r"\s*[\[(](?:feat|ft|featuring)\b[^\])]*[\])]|\s+(?:feat|ft|featuring)\b\.?[^\[(]*",
                   re.IGNORECASE)
GROUP = re.compile(r"[(\[]([^()\[\]]*)[)\]]")
_ANY_CREDIT_SPLIT = re.compile(r"\s*(?:[,;/&]|\bx\b|\bfeat\.?|\bft\.?)\s*", re.IGNORECASE)
REMIX_KINDS = ("remix", "mix", "dub", "edit", "bootleg", "vip", "flip", "rework", "refix", "remake")
_REMIXER_SPLIT = re.compile(r"\s*[,;/]\s*")
_KEY_REMNANT = re.compile(r"^[a-g]$")
EDITION_WORDS = ("extended", "original", "radio")


@dataclass(frozen=True)
class Settings:
    name_format: str = FORMATS[0]
    key_notation: str = KEY_NOTATIONS[0]
    case: str = CASES[0]
    brackets: str = "square"
    title_tag: str = TITLE_TAGS[0]
    artist_case: str = ARTIST_CASES[0]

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
        artist_case=_pick(env, "MODULR_ARTIST_CASE", ARTIST_CASES, d.artist_case),
    )


def bpm_value(raw):
    try:
        value = round(float(raw), 2)
    except (TypeError, ValueError):
        return None
    return int(value) if value.is_integer() else value


def bpm_text(bpm):
    value = bpm_value(bpm)
    return "" if value is None else str(value)


_MUSICAL_TO_CAMELOT = {v: k for k, v in CAMELOT_TO_MUSICAL.items()}


def key_label(key, notation):
    musical = normalize_musical(key) or key
    camelot = _MUSICAL_TO_CAMELOT.get(musical)
    if notation == "musical" or camelot is None:
        return musical
    if notation == "camelot":
        return camelot
    # Open Key: Camelot 8B (C major) is 1d; minor A becomes m, major B becomes d.
    number, letter = int(camelot[:-1]), camelot[-1]
    return f"{(number - 8) % 12 + 1}{'m' if letter == 'A' else 'd'}"


def _cap(word):
    return word[:1].upper() + word[1:].lower() if word else word


def apply_case(text, case):
    if case == "lower":
        return text.lower()
    if case == "upper":
        return text.upper()
    if case == "title":
        return re.sub(r"[^\s\-\[(/]+", lambda m: _cap(m.group(0)), text)
    if case == "sentence":
        lowered = text.lower()
        return re.sub(r"[a-z]", lambda m: m.group(0).upper(), lowered, count=1)
    return text


def strip_decorations(stem):
    while True:
        new = stem
        for pattern in _DECORATIONS:
            new = pattern.sub("", new)
        new = new.rstrip()
        if new == stem:
            return stem
        stem = new


def readable_title(raw, artist=None):
    text = strip_decorations((raw or "").strip())
    text = _NNN.sub("", text)
    halves = ARTIST_DASH.split(text, maxsplit=1)
    if len(halves) == 2 and (not artist or halves[0].strip().lower() == artist.strip().lower()):
        text = halves[1]
    if " " not in text and re.search(r"[-_]", text):
        text = re.sub(r"[-_]+", " ", text)
    text = _GENERIC_EDITION.sub("", text)
    text = _FEAT.sub(" ", text)
    return re.sub(r"\s+", " ", text).strip()


def strip_key_remnants(title, key=None):
    words = title.split()
    tail = 0
    while tail < len(words) - 1 and _KEY_REMNANT.match(words[-1 - tail].lower()):
        tail += 1
    if not tail:
        return title
    before = words[-1 - tail].lower()
    root = (normalize_musical(key) or "")[:1].lower() if key else ""
    if tail >= 2 or before in REMIX_KINDS or words[-1].lower() == root:
        return " ".join(words[:-tail])
    return title


def drop_trailing(words, vocab, keep=0):
    words = list(words)
    while len(words) > keep and words[-1].lower() in vocab:
        words.pop()
    return words


def remix_credits(artist):
    parts = [p.strip() for p in _REMIXER_SPLIT.split(artist or "") if p.strip()]
    return [p for p in parts[1:] if p.lower() != parts[0].lower()]


class RemixTitle:

    def __init__(self, title, artist=None, known=(), album=None):
        self.title, self.artist, self.known, self.album = title, artist, known, album
        words = title.split()
        self.kind, self.before = (words[-1], words[:-1]) if words else ("", [])
        while len(self.before) > 1 and self.before[-1].lower() == self.kind.lower():
            self.before = self.before[:-1]

    @property
    def flattened(self):
        return (not GROUP.search(self.title) and len(self.title.split()) >= 2
                and self.kind.lower() in REMIX_KINDS)

    def restored(self):
        if not self.flattened:
            return self.title
        for source in (self.from_history, self.from_album, self.from_mix_name,
                       self.from_title_credit, self.from_last_credit):
            found = source()
            if found:
                return found
        return self._bracket(self.before, self.kind)

    def from_history(self):
        from .history import lookup
        found = lookup(self.title, self.artist, self.known)
        return re.sub(r"\s+", " ", _FEAT.sub(" ", _GENERIC_EDITION.sub("", found))).strip() if found else None

    def from_album(self):
        from .history import parse
        hit = parse(self.album) if self.album else None
        if not hit:
            return None
        phrase = hit[1].split(" / ")[0].strip()
        named = {self._key(w) for w in phrase.split()[:-1]}
        before = self.before
        while len(before) > 1 and self._key(before[-1]) in named:
            before = before[:-1]
        return f"{' '.join(before)} ({phrase})"

    def from_mix_name(self):
        if self.kind.lower() != "mix":
            return None
        if len(self.before) == 1:
            return self._bracket(self.before, self.kind)
        return self._bracket(self.before[:-1], f"{self.before[-1]} {self.kind}")

    def from_title_credit(self):
        credits = remix_credits(self.artist)
        starts = [i for i, w in enumerate(self.before) if i > 0
                  and any(self._key(w) == self._key(c.split()[0]) for c in credits)]
        if not starts:
            return None
        return self._bracket(self.before[:starts[0]], f"{' '.join(self.before[starts[0]:])} {self.kind}")

    def from_last_credit(self):
        usable = [c for c in remix_credits(self.artist) if c.split()[-1].lower() not in REMIX_KINDS]
        return self._bracket(self.before, f"{usable[-1]} {self.kind}") if usable else None

    @staticmethod
    def _bracket(words, inside):
        return f"{' '.join(words)} ({inside})"

    @staticmethod
    def _key(word):
        return re.sub(r"[^a-z0-9]", "", word.lower())


def restore_remix(title, artist=None, known=(), album=None):
    return RemixTitle(title, artist, known, album).restored()


def artist_list(artist):
    featured = r"(?:feat(?:uring)?|ft)\.?\s+"
    text = re.sub(r"[(\[{]\s*" + featured + r"([^)\]}]+)[)\]}]", r", \1", artist, flags=re.IGNORECASE)
    text = re.sub(r"\s+" + featured, ", ", text, flags=re.IGNORECASE)
    text = re.sub(r"(?<=[^\s,;])\s+(?:[&+×x]|vs\.?|versus|b2b|w/)\s+(?=\S)", ", ", text, flags=re.IGNORECASE)
    parts = re.split(r"[,;]|(?<!\bAC)/|/(?!DC\b)", text, flags=re.IGNORECASE)
    return ", ".join(part.strip() for part in parts if part.strip())


def filename_artist(artist, title):
    if not artist:
        return ""
    in_title = title.lower()
    names = [a.strip() for a in artist.split(",")]
    kept = [a for a in names if a and f"{a.lower()} " not in in_title]
    return ", ".join(kept or names)


def swap_groups(text, left, right):
    return GROUP.sub(lambda m: f"{left}{m.group(1)}{right}", text)


def safe(text):
    text = _UNSAFE.sub("-", text)
    return re.sub(r"\s+", " ", text).strip(" .")


def credited_names(artist, title=""):
    names = [c for c in _ANY_CREDIT_SPLIT.split(artist or "") if c.strip()]
    for group in GROUP.findall(title or ""):
        words = drop_trailing(group.split(), REMIX_KINDS + EDITION_WORDS)
        if words and any(ch.isupper() for ch in " ".join(words)):
            names.append(" ".join(words))
    return sorted({n.strip() for n in names if len(n.strip()) > 1}, key=len, reverse=True)


def case_keeping(text, case, names):
    kept = {}
    for i, name in enumerate(names):
        pattern = re.compile(rf"(?<!\w){re.escape(name)}(?!\w)", re.IGNORECASE)
        token = f"\x00{i}\x00"
        if pattern.search(text):
            text = pattern.sub(token, text)
            kept[token] = name
    text = apply_case(text, case)
    for token, name in kept.items():
        text = text.replace(token, name)
    return text


def build_stem(s, slug_title, title, artist, key=None, bpm=None, copy=None):
    with_key = s.has_key and key and bpm
    label = key_label(key, s.key_notation) if with_key else None
    if s.is_slug:
        stem = apply_case(slug_title, s.case if s.case != "as_tagged" else "lower")
        if copy:
            stem = f"{stem}-{copy}"
        return f"{stem}_{label}_{bpm_text(bpm)}" if with_key else stem
    names = credited_names(artist, title) if s.artist_case == "credited" else []
    stem = case_keeping(title, s.case, names)
    if with_key:
        stem = swap_groups(stem, *BRACKETS["round" if s.brackets == "square" else "square"])
    who = filename_artist(artist, title) if s.has_artist else ""
    if who:
        stem = f"{case_keeping(who, s.case, names)} - {stem}"
    if copy:
        stem = f"{stem} ({copy})"
    if with_key:
        left, right = BRACKETS[s.brackets]
        stem = f"{stem} {left}{label}, {bpm_text(bpm)}{right}"
    return safe(stem)


def clean_title(stem, artist, case, keep_artists=True):
    title = readable_title(stem, artist)
    return case_keeping(title, case, credited_names(artist, title) if keep_artists else [])
