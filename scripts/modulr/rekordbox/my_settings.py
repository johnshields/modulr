import base64
import os
import tempfile
from pathlib import Path

from ..logger import emit, load_request
from .reader import SETTINGS_JSON
from .usb import library_path, pdb_path
from .writer import rekordbox_running

MARKER = "REKORDBOX_SETTINGS: "
SECTIONS = {"MYSETTING.DAT": "player", "MYSETTING2.DAT": "player", "DJMMYSETTING.DAT": "mixer"}


def profile(files):
    from construct import ConstructError
    from pyrekordbox.mysettings.file import FILES, compute_checksum

    result = {"player": {}, "mixer": {}, "files": {}}
    for name, data in files.items():
        if name not in SECTIONS:
            raise ValueError("Unknown My Settings file.")
        try:
            settings = FILES[name].parse(data)
        except ConstructError as exc:
            raise ValueError(f"Invalid settings in {name}.") from exc
        if settings.parsed.checksum != compute_checksum(data, settings.struct):
            raise ValueError(f"Invalid checksum in {name}.")
        result[SECTIONS[name]].update(dict(settings))
        result["files"][name] = base64.b64encode(data).decode("ascii")
    if not files:
        raise ValueError("No player or mixer settings found on this USB.")
    return result


def read_drive(drive):
    library = library_path(drive) or pdb_path(drive)
    if not library:
        raise ValueError("No rekordbox library found on this USB.")
    folder = Path(library).parent.parent
    return profile({name: (folder / name).read_bytes() for name in SECTIONS if (folder / name).is_file()})


def apply_profile(encoded):
    if rekordbox_running():
        raise ValueError("Quit rekordbox before applying My Settings.")
    files = {name: base64.b64decode(value, validate=True) for name, value in encoded.items()}
    profile(files)
    folder = Path(SETTINGS_JSON).parent
    if not folder.is_dir():
        raise ValueError("No local rekordbox settings folder found.")
    backup = Path(tempfile.mkdtemp(prefix="Modulr-MySettings-", dir=folder))
    for name, data in files.items():
        target = folder / name
        if target.exists():
            (backup / name).write_bytes(target.read_bytes())
        (backup / (name + ".new")).write_bytes(data)
    written = []
    try:
        for name in files:
            os.replace(backup / (name + ".new"), folder / name)
            written.append(name)
    except OSError:
        for name in written:
            if (backup / name).exists():
                (folder / name).write_bytes((backup / name).read_bytes())
            else:
                (folder / name).unlink()
        raise
    return {"backup": str(backup)}


def settings_from_file(path):
    request = load_request(path, MARKER)
    if request is None:
        return
    try:
        result = apply_profile(request["apply"]) if "apply" in request else read_drive(request["drive"])
    except (ImportError, OSError, ValueError, KeyError) as exc:
        result = {"error": str(exc)}
    emit(MARKER, result)
