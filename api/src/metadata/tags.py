"""tags

Reads and writes ID3 frames and MP4 atoms.
"""

import os
import re
import shutil
import sys
from abc import ABC, abstractmethod
from contextlib import suppress

from mutagen import MutagenError
from mutagen.aiff import AIFF
from mutagen.id3 import (
    APIC,
    ID3,
    TBPM,
    TIT2,
    TKEY,
    TPE1,
)
from mutagen.mp3 import MP3
from mutagen.mp4 import MP4, AtomDataType, MP4Cover, MP4FreeForm
from mutagen.wave import WAVE

from theory.constants import FRAME_MAP
from theory.keys import normalize_musical
from utils.logger import log, log_error

from . import naming
from .files import preserve_nnn_prefix, slug, taken_by_other

_MP4_ATOMS = {
    "title":  "\xa9nam",
    "artist": "\xa9ART",
    "album":  "\xa9alb",
    "genre":  "\xa9gen",
    "year":   "\xa9day",
}
_MP4_BPM_ATOM = "tmpo"
_MP4_KEY_ATOM = "----:com.apple.iTunes:initialkey"
_MP4_COVER_ATOM = "covr"
_MP4_TRACKNUM_ATOM = "trkn"

_ID3_EXTS = {"mp3", "wav", "aif", "aiff"}
_MP4_EXTS = {"m4a", "mp4", "aac"}
TAG_EXTS = tuple(sorted(f".{ext}" for ext in _ID3_EXTS | _MP4_EXTS))


class _Backend(ABC):
    @abstractmethod
    def has_pair(self, path) -> bool: ...
    @abstractmethod
    def read_pair(self, path) -> tuple: ...
    @abstractmethod
    def read_frame(self, path, frame) -> str | None: ...
    @abstractmethod
    def write_pair(self, path, bpm, musical, title=None, artist=None): ...
    @abstractmethod
    def set_title(self, path, new_title): ...
    @abstractmethod
    def set_tag(self, path, frame, value): ...
    @abstractmethod
    def set_tags(self, path, kvs): ...
    @abstractmethod
    def set_artwork(self, path, data, mime): ...
    @abstractmethod
    def read_artwork(self, path) -> tuple: ...
    @abstractmethod
    def remove_artwork(self, path): ...
    @abstractmethod
    def rewrite_normalized_key(self, path, musical): ...
    @abstractmethod
    def sync_title_to_filename(self, path): ...

    @staticmethod
    def _tidy(text):
        return text

    def read_artist(self, path):
        return self._tidy(self.read_frame(path, "artist"))

    def read_title(self, path):
        return self._tidy(self.read_frame(path, "title"))


class _ID3Backend(_Backend):

    def _open(self, path):
        ext = path.lower().rsplit(".", 1)[-1]
        cls = MP3 if ext == "mp3" else (AIFF if ext in ("aif", "aiff") else WAVE)
        try:
            audio = cls(path, ID3=ID3) if ext == "mp3" else cls(path)
            if audio.tags is None:
                audio.add_tags()
            return audio
        except (MutagenError, OSError, ValueError):
            return None

    @staticmethod
    def _save(audio):
        audio.save(v2_version=3)

    def has_pair(self, path):
        audio = self._open(path)
        if audio is None or audio.tags is None:
            return False
        return audio.tags.get("TBPM") is not None and audio.tags.get("TKEY") is not None

    def read_pair(self, path):
        audio = self._open(path)
        if audio is None or audio.tags is None:
            return None, None
        raw_key = None
        if (tag := audio.tags.get("TKEY")) and tag.text:
            raw_key = tag.text[0] or None
        key = normalize_musical(raw_key) if raw_key else None
        bpm = None
        if (tag := audio.tags.get("TBPM")) and tag.text:
            bpm = naming.bpm_value(tag.text[0])
        return key, bpm

    def read_frame(self, path, frame):
        audio = self._open(path)
        if audio is None: return None
        cls = FRAME_MAP.get(frame)
        if cls is None or audio.tags is None: return None
        tag = audio.tags.get(cls.__name__)
        if not tag or not tag.text: return None
        return str(tag.text[0]) or None

    def write_pair(self, path, bpm, musical, title=None, artist=None):
        audio = self._open(path)
        if audio is None: return
        audio.tags.add(TBPM(encoding=3, text=naming.bpm_text(bpm)))
        audio.tags.add(TKEY(encoding=3, text=musical))
        if title: audio.tags.add(TIT2(encoding=3, text=title))
        if artist: audio.tags.add(TPE1(encoding=3, text=artist))
        self._save(audio)

    def set_title(self, path, new_title):
        audio = self._open(path)
        if audio is None: log_error(path); return
        audio.tags.add(TIT2(encoding=3, text=new_title))
        self._save(audio)

    def set_tag(self, path, frame, value):
        if FRAME_MAP.get(frame) is None:
            log_error(f"unknown frame {frame}"); return
        self.set_tags(path, {frame: value})

    def set_tags(self, path, kvs):
        audio = self._open(path)
        if audio is None: log_error(path); return
        for k, v in kvs.items():
            cls = FRAME_MAP.get(k)
            if cls is None: continue
            if v in (None, ""):
                audio.tags.delall(cls.__name__)
                continue
            audio.tags.add(cls(encoding=3, text=str(v)))
        self._save(audio)

    def set_artwork(self, path, data, mime):
        audio = self._open(path)
        if audio is None: log_error(path); return
        audio.tags.delall("APIC")
        audio.tags.add(APIC(encoding=3, mime=mime, type=3, desc="Cover", data=data))
        self._save(audio)

    def read_artwork(self, path):
        audio = self._open(path)
        if audio is None or audio.tags is None: return None, None
        pics = audio.tags.getall("APIC")
        if not pics: return None, None
        pic = pics[0]
        return pic.data, (pic.mime or "image/jpeg")

    def remove_artwork(self, path):
        audio = self._open(path)
        if audio is None or audio.tags is None: return
        audio.tags.delall("APIC")
        self._save(audio)

    def rewrite_normalized_key(self, path, musical):
        audio = self._open(path)
        if audio is None: return
        current = audio.tags.get("TKEY")
        if current and current.text and current.text[0] == musical:
            return
        audio.tags.add(TKEY(encoding=3, text=musical))
        with suppress(MutagenError, OSError, ValueError):
            self._save(audio)

    def sync_title_to_filename(self, path):
        stem = os.path.splitext(os.path.basename(path))[0]
        audio = self._open(path)
        if audio is None: return
        audio.tags.add(TIT2(encoding=3, text=stem))
        self._save(audio)


class _MP4Backend(_Backend):

    def _open(self, path):
        try:
            return MP4(path)
        except (MutagenError, OSError, ValueError):
            return None

    @staticmethod
    def _save(audio):
        audio.save()

    @staticmethod
    def _freeform(value):
        return MP4FreeForm(value.encode("utf-8"), dataformat=AtomDataType.UTF8)

    @staticmethod
    def _decode_freeform(items):
        if not items: return None
        item = items[0]
        if isinstance(item, bytes):
            return item.decode("utf-8", errors="ignore").strip() or None
        return str(item).strip() or None

    def has_pair(self, path):
        audio = self._open(path)
        if audio is None: return False
        return _MP4_BPM_ATOM in audio and _MP4_KEY_ATOM in audio

    def read_pair(self, path):
        audio = self._open(path)
        if audio is None: return None, None
        bpm = None
        if (v := audio.get(_MP4_BPM_ATOM)) and v:
            # MP4's tempo atom holds whole numbers only.
            try: bpm = int(v[0])
            except (ValueError, TypeError): pass
        raw_key = self._decode_freeform(audio.get(_MP4_KEY_ATOM))
        key = normalize_musical(raw_key) if raw_key else None
        return key, bpm

    def read_frame(self, path, frame):
        audio = self._open(path)
        if audio is None: return None
        atom, kind = self._atom_for(frame)
        if atom is None: return None
        v = audio.get(atom)
        if not v: return None
        if kind == "trkn":
            pair = v[0]
            try:
                n, total = pair
                return f"{n}/{total}" if total else str(n)
            except (TypeError, ValueError):
                return str(pair)
        return str(v[0]) or None

    @staticmethod
    def _tidy(text):
        return (text.strip() or None) if text else None

    def write_pair(self, path, bpm, musical, title=None, artist=None):
        audio = self._open(path)
        if audio is None: return
        audio[_MP4_BPM_ATOM] = [round(float(bpm))]
        audio[_MP4_KEY_ATOM] = [self._freeform(musical)]
        if title: audio[_MP4_ATOMS["title"]] = [title]
        if artist: audio[_MP4_ATOMS["artist"]] = [artist]
        self._save(audio)

    def set_title(self, path, new_title):
        audio = self._open(path)
        if audio is None: log_error(path); return
        audio[_MP4_ATOMS["title"]] = [new_title]
        self._save(audio)

    def _atom_for(self, frame):
        if frame == "bpm": return _MP4_BPM_ATOM, "int"
        if frame == "key": return _MP4_KEY_ATOM, "freeform"
        if frame == "tracknum": return _MP4_TRACKNUM_ATOM, "trkn"
        atom = _MP4_ATOMS.get(frame)
        return (atom, "str") if atom else (None, None)

    def set_tag(self, path, frame, value):
        atom, kind = self._atom_for(frame)
        if atom is None:
            log_error(f"unknown frame {frame}"); return
        if kind == "int" and value != "":
            try: round(float(value))
            except (ValueError, TypeError):
                log_error(f"{frame} expects int"); return
        self.set_tags(path, {frame: value})

    @staticmethod
    def _parse_trkn(raw):
        try:
            if "/" in raw:
                a, b = raw.split("/", 1)
                return int(a), int(b)
            return int(raw), 0
        except (ValueError, TypeError):
            return 0, 0

    def set_tags(self, path, kvs):
        audio = self._open(path)
        if audio is None: log_error(path); return
        for k, v in kvs.items():
            atom, kind = self._atom_for(k)
            if atom is None: continue
            if v in (None, ""):
                audio.pop(atom, None)
                continue
            if kind == "int":
                try: audio[atom] = [round(float(v))]
                except (ValueError, TypeError): continue
            elif kind == "freeform":
                audio[atom] = [self._freeform(str(v))]
            elif kind == "trkn":
                audio[atom] = [self._parse_trkn(str(v))]
            else:
                audio[atom] = [str(v)]
        self._save(audio)

    def set_artwork(self, path, data, mime):
        audio = self._open(path)
        if audio is None: log_error(path); return
        fmt = MP4Cover.FORMAT_PNG if mime == "image/png" else MP4Cover.FORMAT_JPEG
        audio[_MP4_COVER_ATOM] = [MP4Cover(data, imageformat=fmt)]
        self._save(audio)

    def read_artwork(self, path):
        audio = self._open(path)
        if audio is None: return None, None
        covers = audio.get(_MP4_COVER_ATOM) or []
        if not covers: return None, None
        cov = covers[0]
        mime = "image/png" if cov.imageformat == MP4Cover.FORMAT_PNG else "image/jpeg"
        return bytes(cov), mime

    def remove_artwork(self, path):
        audio = self._open(path)
        if audio is None: return
        audio.pop(_MP4_COVER_ATOM, None)
        self._save(audio)

    def rewrite_normalized_key(self, path, musical):
        audio = self._open(path)
        if audio is None: return
        current = self._decode_freeform(audio.get(_MP4_KEY_ATOM))
        if current == musical: return
        audio[_MP4_KEY_ATOM] = [self._freeform(musical)]
        with suppress(MutagenError, OSError, ValueError):
            self._save(audio)

    def sync_title_to_filename(self, path):
        stem = os.path.splitext(os.path.basename(path))[0]
        audio = self._open(path)
        if audio is None: return
        audio[_MP4_ATOMS["title"]] = [stem]
        self._save(audio)


class TagIO:

    _id3_backend = _ID3Backend()
    _mp4_backend = _MP4Backend()

    def _backend(self, path) -> _Backend | None:
        ext = path.lower().rsplit(".", 1)[-1]
        if ext in _ID3_EXTS: return self._id3_backend
        if ext in _MP4_EXTS: return self._mp4_backend
        return None

    def has_pair(self, path):
        b = self._backend(path); return b.has_pair(path) if b else False

    def read_pair(self, path):
        b = self._backend(path); return b.read_pair(path) if b else (None, None)

    def read_artist(self, path):
        b = self._backend(path); return b.read_artist(path) if b else None

    def read_title(self, path):
        b = self._backend(path); return b.read_title(path) if b else None

    def read_frame(self, path, frame):
        b = self._backend(path); return b.read_frame(path, frame) if b else None

    def write_pair(self, path, bpm, musical, title=None, artist=None):
        b = self._backend(path)
        if b: b.write_pair(path, bpm, musical, title=title, artist=artist)

    def set_title(self, path, new_title):
        b = self._backend(path)
        if b is None: log_error(path); return
        b.set_title(path, new_title)
        log(f"TITLE_SET: {os.path.basename(path)} -> {new_title}")

    def set_tag(self, path, frame, value):
        b = self._backend(path)
        if b is None: log_error(path); return
        b.set_tag(path, frame, value)
        log(f"TAG_SET: {os.path.basename(path)} {frame}={value}")

    def set_tags(self, path, kvs):
        b = self._backend(path)
        if b is None: log_error(path); return
        b.set_tags(path, kvs)
        log(f"TAGS_SET: {os.path.basename(path)}")

    def carry_metadata(self, src, dst):
        src_b = self._backend(src)
        dst_b = self._backend(dst)
        if src_b is None or dst_b is None:
            return

        key, bpm = src_b.read_pair(src)
        artist = src_b.read_artist(src)
        kvs = {}
        if key: kvs["key"] = key
        if bpm: kvs["bpm"] = bpm
        if artist: kvs["artist"] = artist
        for frame in ("title", "album", "genre", "year", "tracknum"):
            value = src_b.read_frame(src, frame)
            if value is not None:
                kvs[frame] = value
        if kvs:
            dst_b.set_tags(dst, kvs)

        data, mime = src_b.read_artwork(src)
        if data and mime:
            dst_b.set_artwork(dst, data, mime)

    def set_artwork(self, path, image_path, mime):
        b = self._backend(path)
        if b is None: log_error(path); return
        if image_path == "/dev/stdin":
            data = sys.stdin.buffer.read()
        else:
            with open(image_path, "rb") as f:
                data = f.read()
        b.set_artwork(path, data, mime)
        log(f"ARTWORK_SET: {os.path.basename(path)}")

    def remove_artwork(self, path):
        b = self._backend(path)
        if b is None: return
        b.remove_artwork(path)
        log(f"ARTWORK_REMOVED: {os.path.basename(path)}")

    def rewrite_normalized_key(self, path, musical):
        b = self._backend(path)
        if b: b.rewrite_normalized_key(path, musical)

    def sync_title_to_filename(self, path):
        b = self._backend(path)
        if not b:
            return
        s = naming.settings()
        if s.title_tag != "clean":
            b.sync_title_to_filename(path)
            return
        stem = os.path.splitext(os.path.basename(path))[0]
        title = naming.clean_title(stem, self.read_artist(path), s.case, s.artist_case == "credited")
        if title:
            b.set_tag(path, "title", title)

    def rename_and_sync_title(self, old_path, new_path):
        if old_path != new_path:
            if taken_by_other(old_path, new_path):
                return False
            shutil.move(old_path, new_path)
            log(f"MOVED: {os.path.abspath(old_path)}\t{os.path.abspath(new_path)}")
        self.sync_title_to_filename(new_path)
        return old_path != new_path

    def build_clean_stem(self, path, filename):
        artist = self.read_artist(path)
        title_tag = self.read_title(path)
        if title_tag:
            raw = title_tag
            if not artist:
                halves = naming.ARTIST_DASH.split(raw, maxsplit=1)
                if len(halves) == 2:
                    raw = halves[1]
            raw = re.sub(rf"_{naming.KEY}_{naming.BPM}$", "", raw, flags=re.IGNORECASE)
            title_part = slug(raw)
            title_part = re.sub(r"-\d{1,2}[abmd]-\d{2,3}$", "", title_part)
        else:
            stem, _ext = os.path.splitext(filename)
            halves = naming.ARTIST_DASH.split(stem, maxsplit=1)
            if len(halves) == 2:
                stem = halves[1]
            parts = stem.split("_")
            while (len(parts) >= 3
                   and re.fullmatch(naming.BPM, parts[-1])
                   and re.match(r"^[A-Za-z0-9#]{1,6}$", parts[-2])):
                parts = parts[:-2]
            if len(parts) >= 2 and re.match(r"^\d{2,3}$", parts[0]):
                parts = parts[1:]
            title_part = slug(parts[0]) if parts else ""

        title_part = re.sub(r"-(?:feat|ft|featuring)(?:-.*)?$", "", title_part)
        stripped = self._strip_artist_tokens(title_part, artist)
        stripped = self._strip_edition(stripped)
        phrase = (self._extract_remix_phrase(title_tag or "")
                  or self._extract_remix_phrase(os.path.splitext(filename)[0]))
        if phrase:
            pslug = slug(phrase)
            if pslug and pslug not in stripped:
                stripped = f"{stripped}-{pslug}" if stripped else pslug
        return stripped

    @staticmethod
    def _strip_artist_tokens(title_part, artist):
        if not artist:
            return title_part
        artist_tokens = {t for t in slug(artist).split("-") if t}
        if not artist_tokens:
            return title_part
        tokens = title_part.split("-")
        cleaned = "-".join(t for t in tokens if t and t not in artist_tokens)
        return cleaned or title_part

    _EDITIONS = sorted([
        "extended-mix", "extended-version", "extended-edit",
        "original-mix", "original-version", "original-edit",
        "radio-edit", "radio-version", "radio-mix",
        "club-mix", "club-edit", "album-version", "single-version",
    ], key=len, reverse=True)

    @classmethod
    def _strip_edition(cls, stem):
        for ed in cls._EDITIONS:
            if stem != ed and stem.endswith("-" + ed):
                return stem[: -len(ed) - 1]
        return stem

    _REMIX_KINDS = frozenset((*naming.REMIX_KINDS, "version"))

    @classmethod
    def _extract_remix_phrase(cls, raw):
        editions = set(cls._EDITIONS)
        for grp in naming.GROUP.findall(raw or ""):
            grp = grp.strip()
            if not grp or slug(grp) in editions:
                continue
            words = grp.split()
            if len(words) >= 2 and words[-1].lower() in cls._REMIX_KINDS:
                return grp
        return ""

    @classmethod
    def _remixer_name(cls, raw):
        words = cls._extract_remix_phrase(raw).split()[:-1]
        return " ".join(naming.drop_trailing(words, naming.EDITION_WORDS))

    def derived_artist(self, path, filename):
        existing = (self.read_artist(path) or "").strip()
        title_tag = self.read_title(path)
        raw = title_tag or os.path.splitext(filename)[0]
        remixer = self._remixer_name(title_tag or "") or self._remixer_name(os.path.splitext(filename)[0])
        if existing:
            original = existing
        else:
            halves = naming.ARTIST_DASH.split(raw, maxsplit=1)
            original = halves[0].strip() if len(halves) == 2 else ""
        if remixer and remixer.lower() not in original.lower():
            original = f"{original}, {remixer}" if original else remixer
        return naming.artist_list(original)

    def derived_name(self, path, filename, key=None, bpm=None, copy=None):
        s = naming.settings()
        ext = os.path.splitext(filename)[1].lower() or ".mp3"
        artist = (self.read_artist(path) or "").strip()
        title = naming.readable_title(self.read_title(path) or os.path.splitext(filename)[0], artist or None)
        if not artist:
            artist = self.derived_artist(path, filename)
        else:
            artist = naming.artist_list(artist)
        if not s.is_slug:
            title = naming.strip_key_remnants(title, key)
            title = naming.restore_remix(title, artist, self._history(), self.read_album(path))
        slug_title = self.build_clean_stem(path, filename) if s.is_slug else ""
        return naming.build_stem(s, slug_title, title, artist, key, bpm, copy) + ext

    _known = None

    @staticmethod
    def read_album(path):
        try:
            from mutagen import File
            audio = File(path, easy=True)
            return (audio.get("album") or [""])[0] if audio else ""
        except (MutagenError, OSError, ValueError, TypeError):
            return ""

    @classmethod
    def _history(cls):
        if cls._known is None:
            from . import history
            cls._known = history.entries()
        return cls._known

    def derived_dj_name(self, path, key, bpm, keep_numbers=False):
        filename = os.path.basename(path)
        new_name = self.derived_name(path, filename, key, bpm)
        if keep_numbers and naming.settings().is_slug:
            new_name = preserve_nnn_prefix(filename, new_name)
        return new_name
