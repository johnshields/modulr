"""my_settings

Transfers player and mixer settings between profiles, USB and rekordbox.
"""

import base64
import os
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from utils.logger import emit, load_request

from .backup import USB_BACKUP_DIR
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


def settings_folder(drive):
    library = library_path(drive) or pdb_path(drive)
    if not library:
        raise ValueError("No rekordbox library found on this USB.")
    return Path(library).parent.parent


def read_drive(drive):
    folder = settings_folder(drive)
    return profile({name: (folder / name).read_bytes() for name in SECTIONS if (folder / name).is_file()})


def decode_files(encoded):
    return {name: base64.b64decode(value, validate=True) for name, value in encoded.items()}


def edited_files(encoded, values):
    from pyrekordbox.mysettings.file import FILES, compute_checksum

    files = decode_files(encoded)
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


WAVEFORM_KEY = "ColorTypeV600"
WAVEFORM_COLORS = {"Blue": 0, "RGB": 1, "3Band": 3}


def performance_settings(player, waveform=None):
    switch = {"on": 1, "off": 0}
    tempo = {"six": 6, "ten": 10, "sixteen": 16}
    jumps = {"one": 1, "two": 2, "four": 4, "eight": 8, "sixteen": 16, "thirtytwo": 32, "sixtyfour": 64}
    play, preferences = {}, {}
    if waveform is not None:
        if waveform not in WAVEFORM_COLORS:
            raise ValueError("Unknown waveform color.")
        preferences[WAVEFORM_KEY] = WAVEFORM_COLORS[waveform]
    for index in range(4):
        deck = index + 1
        play[f"TempoRange{index}"] = tempo.get(player.get("tempo_range"))
        play[f"Vinyl{index}"] = {"vinyl": 1, "cdj": 0}.get(player.get("jog_mode"))
        preferences[f"Player{index}_MasterTempo"] = switch.get(player.get("master_tempo"))
        preferences[f"AutoCueEnableDeck{deck}"] = switch.get(player.get("auto_cue"))
        preferences[f"Player{deck}_Quantize"] = switch.get(player.get("quantize"))
        preferences[f"Player{deck}_BeatJumpBeat"] = jumps.get(player.get("beat_jump_beat_value"))
    return {"PlaySettings.xml": play, "rekordbox3.settings": preferences}


def update_preferences(path, settings):
    if path.is_symlink():
        raise ValueError(f"Cannot replace a symbolic link for {path.name}.")
    raw = path.read_bytes()
    try:
        root = ET.fromstring(raw)
    except ET.ParseError as exc:
        raise ValueError(f"Could not read {path.name}. No settings changed.") from exc
    if root.tag != "PROPERTIES":
        raise ValueError(f"Unrecognized {path.name}. No settings changed.")
    updated, matched = raw, 0
    for entry in root.findall("VALUE"):
        key = entry.get("name")
        value = settings.get(key)
        if value is None or "val" not in entry.attrib:
            continue
        prefix = f'<VALUE name="{key}" val="'.encode()
        old = prefix + entry.get("val").encode() + b'"/>'
        if raw.count(old) != 1:
            continue
        updated = updated.replace(old, prefix + str(value).encode() + b'"/>')
        matched += 1
    # rekordbox omits the colour key until the first manual selection.
    if WAVEFORM_KEY in settings and root.find(f"VALUE[@name='{WAVEFORM_KEY}']") is None:
        ending = b"</PROPERTIES>"
        before, close, after = updated.rpartition(ending)
        if not close:
            raise ValueError("Could not apply waveform color.")
        newline = b"\r\n" if b"\r\n" in raw else b"\n"
        entry = f'  <VALUE name="{WAVEFORM_KEY}" val="{settings[WAVEFORM_KEY]}"/>'.encode()
        updated = before + entry + newline + close + after
        matched += 1
    return updated if updated != raw else None, matched


def apply_profile(encoded, values=None, drive=None, waveform=None):
    if rekordbox_running():
        raise ValueError("Quit rekordbox before applying DJ System.")
    files = edited_files(encoded, values or {})
    matched = 0
    if drive is not None:
        volume = Path(drive).resolve()
        if volume.parent != Path("/Volumes") or not volume.is_mount():
            raise ValueError("The selected USB is no longer mounted.")
        folder = settings_folder(drive)
        if folder.resolve().parent != volume:
            raise ValueError("Invalid USB settings folder.")
        backups = Path(USB_BACKUP_DIR)
        backups.mkdir(parents=True, exist_ok=True)
    else:
        folder = backups = Path(SETTINGS_JSON).parent
        if not folder.is_dir():
            raise ValueError("No local rekordbox settings folder found.")
        for name, settings in performance_settings(profile(files)["player"], waveform).items():
            path = folder / name
            if path.is_file():
                data, count = update_preferences(path, settings)
                matched += count
                if data is not None:
                    files[name] = data
    backup = Path(tempfile.mkdtemp(prefix="Modulr-MySettings-", dir=backups))
    with tempfile.TemporaryDirectory(prefix=".modulr-settings-", dir=folder) as staging:
        replace_files(files, folder, backup, Path(staging))
    return {"backup": str(backup), "performance": matched}


def replace_files(files, folder, backup, staging):
    for name, data in files.items():
        target = folder / name
        if target.is_symlink():
            raise ValueError(f"Cannot replace a symbolic link for {name}.")
        if target.exists():
            (backup / name).write_bytes(target.read_bytes())
        (staging / name).write_bytes(data)
        if name not in SECTIONS:
            (staging / name).chmod(target.stat().st_mode & 0o777)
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
            result = apply_profile(request["apply"], request.get("values"), request.get("export"), request.get("waveform"))
        elif "inspect" in request:
            result = profile(decode_files(request["inspect"]))
        else:
            result = read_drive(request["drive"])
    except (ImportError, OSError, ValueError, KeyError) as exc:
        result = {"error": str(exc)}
    emit(MARKER, result)
