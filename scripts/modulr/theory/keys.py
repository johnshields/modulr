"""keys

Normalises musical key names and wheel notation.
"""

import re

from .constants import CAMELOT_TO_MUSICAL, MADMOM_KEY_TO_MUSICAL, MUSICAL

_PC_BY_NAME = {
    "C": 0, "C#": 1, "DB": 1, "D": 2, "D#": 3, "EB": 3, "E": 4, "FB": 4,
    "F": 5, "E#": 5, "F#": 6, "GB": 6, "G": 7, "G#": 8, "AB": 8, "A": 9,
    "A#": 10, "BB": 10, "B": 11, "CB": 11,
}


def normalize_musical(raw):
    if not raw:
        return None
    s = raw.strip()

    if s.upper() in CAMELOT_TO_MUSICAL:
        return CAMELOT_TO_MUSICAL[s.upper()]
    if s in MADMOM_KEY_TO_MUSICAL:
        return MADMOM_KEY_TO_MUSICAL[s]

    okn = re.match(r"^(\d{1,2})([mMdD])$", s)
    if okn and 1 <= (n := int(okn.group(1))) <= 12:
        cam = f"{((n + 6) % 12) + 1}{'A' if okn.group(2).lower() == 'm' else 'B'}"
        return CAMELOT_TO_MUSICAL.get(cam, raw)

    pitch, rest = _split_pitch(s.replace(" ", ""))
    if pitch is None or pitch[0] not in "ABCDEFG":
        return raw

    pc = _PC_BY_NAME.get(pitch.upper())
    if pc is None:
        return raw
    rest_lower = rest.lower()
    is_minor = rest_lower == "m" or rest_lower.startswith(("min", "moll"))
    return MUSICAL[(pc, 0 if is_minor else 1)]


def musical_to_pc_mode(musical):
    for (pc, mode), label in MUSICAL.items():
        if label == musical:
            return pc, mode
    raise ValueError(f"unmapped musical {musical!r}")


def _split_pitch(rest):
    if len(rest) >= 2 and rest[1] in ("#", "b", "B") and rest[0].isalpha():
        if rest[1] == "B" and rest[0].upper() in "ACDEFG":
            third = rest[2:3]
            if third.isalpha() and third.upper() != "M":
                return rest[0].upper(), rest[1:]
            return rest[0].upper() + "b", rest[2:]
        accidental = "#" if rest[1] == "#" else "b"
        return rest[0].upper() + accidental, rest[2:]
    if rest and rest[0].isalpha():
        return rest[0].upper(), rest[1:]
    return None, rest
