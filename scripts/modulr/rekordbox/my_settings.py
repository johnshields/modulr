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

    result = {"player": {}, "mixer": {}, "files": {}, "choices": {}}
    for name, data in files.items():
        if name not in SECTIONS:
            raise ValueError("Unknown DJ System file.")
        try:
            settings = FILES[name].parse(data)
        except ConstructError as exc:
            raise ValueError(f"Invalid settings in {name}.") from exc
        if settings.parsed.checksum != compute_checksum(data, settings.struct):
            raise ValueError(f"Invalid checksum in {name}.")
        result[SECTIONS[name]].update(dict(settings))
        for field in settings.struct.data.subcon.subcons:
            if field.name in settings.defaults:
                result["choices"][field.name] = list(map(str, field.subcon.encmapping))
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


def edited_files(encoded, values):
    from pyrekordbox.mysettings.file import FILES, compute_checksum

    files = {name: base64.b64decode(value, validate=True) for name, value in encoded.items()}
    original = profile(files)
    for name, raw in files.items():
        settings = FILES[name].parse(raw)
        data = bytearray(raw)
        offset = 0
        for part in settings.struct.subcons:
            if part.name == "data":
                for field in part.subcon.subcons:
                    key = field.name
                    if key in settings.defaults and key in values and values[key] != settings[key]:
                        if values[key] not in original["choices"][key]:
                            raise ValueError(f"Invalid value for {key}.")
                        data[offset:offset + field.sizeof()] = field.build(values[key])
                    offset += field.sizeof()
                continue
            if part.name == "checksum":
                checksum = compute_checksum(bytes(data), settings.struct)
                data[offset:offset + part.sizeof()] = part.build(checksum)
            offset += part.sizeof()
        files[name] = bytes(data)
    profile(files)
    return files


def apply_profile(encoded, values=None, drive=None):
    if rekordbox_running():
        raise ValueError("Quit rekordbox before applying DJ System.")
    files = edited_files(encoded, values or {})
    if drive is not None:
        volume = Path(drive).resolve()
        if volume.parent != Path("/Volumes") or not volume.is_mount():
            raise ValueError("The selected USB is no longer mounted.")
        library = library_path(drive) or pdb_path(drive)
        if not library:
            raise ValueError("No rekordbox library found on this USB.")
        folder = Path(library).parent.parent
        if folder.resolve().parent != volume:
            raise ValueError("Invalid USB settings folder.")
        backups = Path.home() / "Library/Application Support/Modulr/usb-backups"
        backups.mkdir(parents=True, exist_ok=True)
    else:
        folder = backups = Path(SETTINGS_JSON).parent
        if not folder.is_dir():
            raise ValueError("No local rekordbox settings folder found.")
    backup = Path(tempfile.mkdtemp(prefix="Modulr-MySettings-", dir=backups))
    with tempfile.TemporaryDirectory(prefix=".modulr-settings-", dir=folder) as staging:
        replace_files(files, folder, backup, Path(staging))
    return {"backup": str(backup)}


def replace_files(files, folder, backup, staging):
    for name, data in files.items():
        target = folder / name
        if target.is_symlink():
            raise ValueError(f"Cannot replace a symbolic link for {name}.")
        if target.exists():
            (backup / name).write_bytes(target.read_bytes())
        (staging / name).write_bytes(data)
    written = []
    try:
        for name in files:
            os.replace(staging / name, folder / name)
            written.append(name)
            if (folder / name).read_bytes() != files[name]:
                raise OSError(f"Could not verify {name}.")
    except OSError:
        for name in written:
            if (backup / name).exists():
                (folder / name).write_bytes((backup / name).read_bytes())
            else:
                (folder / name).unlink()
        raise


def settings_from_file(path):
    request = load_request(path, MARKER)
    if request is None:
        return
    try:
        if "apply" in request:
            result = apply_profile(request["apply"], request.get("values"), request.get("export"))
        elif "inspect" in request:
            result = profile({k: base64.b64decode(v, validate=True) for k, v in request["inspect"].items()})
        else:
            result = read_drive(request["drive"])
    except (ImportError, OSError, ValueError, KeyError) as exc:
        result = {"error": str(exc)}
    emit(MARKER, result)
