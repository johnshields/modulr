"""kurlname

Generates playlist names from adjectives and musical terms.
"""

import functools
import re
import secrets
import unicodedata

MARKER = "PLAYLIST_NAME: "

_MIN_LENGTH, _MAX_LENGTH = 3, 12

_STOPLIST = frozenset(["ccm", "leona", "marfa", "raison", "raj", "sambal"])


def _fold(word: str) -> str:
    return unicodedata.normalize("NFKD", word.strip()).encode("ascii", "ignore").decode().lower()


def _usable(word: str) -> bool:
    return re.fullmatch(r"[a-z]+", word) is not None and _MIN_LENGTH <= len(word) <= _MAX_LENGTH and word not in _STOPLIST


@functools.lru_cache(maxsize=1)
def _nouns() -> tuple[str, ...]:
    try:
        from faker_music.genres import genre_list
        from faker_music.instruments import instrument_list
    except ImportError:
        return ()

    words = [w for entry in instrument_list for w in entry["instruments"]]
    for entry in genre_list:
        words.append(entry["genre"])
        words.extend(entry["subgenres"])
    return tuple(sorted(w for w in {_fold(w) for w in words} if _usable(w)))


def generate() -> str:
    from coolname import generate as coolname_words
    from coolname import generate_slug

    nouns = _nouns()
    if not nouns:
        return generate_slug(2)
    return f"{coolname_words(2)[0]}-{secrets.choice(nouns)}"


def playlist_name() -> str:
    return generate().replace("-", "_")


def print_playlist_name() -> None:
    print(MARKER + playlist_name(), flush=True)
