"""Tests for modulr.rekordbox.usb against an export.pdb and analysis files built here (no drive needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_usb
"""
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.usb import (analysis, cue_rows, marks, parse, playlist_rows, read_export, text,
                                  track_rows)

PAGE = 1024
TRACKS, KEYS, TREE, ENTRIES = 0, 5, 7, 8


def short(value):
    raw = value.encode("ascii")
    return bytes([(len(raw) + 1) << 1 | 1]) + raw


def wide(value):
    raw = value.encode("utf-16-le")
    return bytes([0x90]) + struct.pack("<H", len(raw) + 4) + b"\0" + raw


def long_ascii(value):
    raw = value.encode("ascii")
    return bytes([0x40]) + struct.pack("<H", len(raw) + 4) + b"\0" + raw


def page(index, kind, following, rows, present=None, flags=0x34):
    heap, offsets = b"", []
    for row in rows:
        offsets.append(len(heap))
        heap += row
    body = bytearray(PAGE)
    counts = len(rows) | len(rows) << 13
    body[:0x28] = (struct.pack("<6I", 0, index, kind, following, 1, 0) + counts.to_bytes(3, "little")
                   + bytes([flags]) + bytes(12))
    body[0x28:0x28 + len(heap)] = heap
    for group in range((len(rows) + 15) // 16):
        base = PAGE - group * 0x24
        chunk = offsets[group * 16:group * 16 + 16]
        bits = (1 << len(chunk)) - 1 if present is None else present
        struct.pack_into("<H", body, base - 4, bits)
        for row, offset in enumerate(chunk):
            struct.pack_into("<H", body, base - 6 - 2 * row, offset)
    return bytes(body)


def track(track_id, path, anlz, tempo=0, key=0):
    fixed = bytearray(0x5E)
    struct.pack_into("<I", fixed, 32, key)
    struct.pack_into("<I", fixed, 56, tempo)
    struct.pack_into("<I", fixed, 72, track_id)
    strings = [b"\x03"] * 21
    strings[14], strings[20] = short(anlz), path
    at, table, blob = 0x5E + 42, [], b""
    for value in strings:
        table.append(at + len(blob))
        blob += value
    return bytes(fixed) + struct.pack("<21H", *table) + blob


def node(node_id, name, parent=0, order=0, folder=False):
    return struct.pack("<5I", parent, 0, order, node_id, int(folder)) + short(name)


def export(tables):
    """A database of one page per table, after the header page; `tables` is [(type, [page, ...])]."""
    pages, heads, index = [], [], 1
    for kind, chain in tables:
        first = index
        for position, make in enumerate(chain):
            pages.append(make(index, index + 1 if position + 1 < len(chain) else 999))
            index += 1
        heads.append(struct.pack("<4I", kind, 0, first, index - 1))
    header = struct.pack("<7I", 0, PAGE, len(heads), index, 0, 1, 0) + b"".join(heads)
    return header.ljust(PAGE, b"\0") + b"".join(pages)


def sample():
    return export([
        (KEYS, [lambda i, n: page(i, KEYS, n, [struct.pack("<II", 3, 3) + short("Fm")])]),
        (TRACKS, [
            # The first page of a table is an index page whose rows are not real.
            lambda i, n: page(i, TRACKS, n, [b"\xff" * 8], flags=0x64),
            lambda i, n: page(i, TRACKS, n, [
                track(1, short("/Contents/A/one.mp3"), "/PIONEER/USBANLZ/P001/0001/ANLZ0000.DAT", 12800, 3),
                track(2, wide("/Contents/B/dvě.mp3"), "/PIONEER/USBANLZ/P001/0002/ANLZ0000.DAT"),
                track(9, short("/Contents/gone.mp3"), ""),
            ], present=0b011),
            lambda i, n: page(i, TRACKS, n, [track(3, long_ascii("/Contents/C/three.wav"), "", 17450)]),
        ]),
        (TREE, [lambda i, n: page(i, TREE, n, [
            node(5, "Later", order=2), node(4, "Sets", order=1, folder=True),
            node(6, "Warm Up", parent=4, order=1), node(7, "Empty", parent=4, order=0),
        ])]),
        (ENTRIES, [lambda i, n: page(i, ENTRIES, n, [
            struct.pack("<3I", 2, 1, 6), struct.pack("<3I", 1, 3, 6), struct.pack("<3I", 3, 9, 6),
            struct.pack("<3I", 1, 2, 5),
        ])]),
    ])


class StringTests(unittest.TestCase):
    def test_reads_each_encoding(self):
        for encoded, expected in ((short("Am"), "Am"), (wide("dvě"), "dvě"), (long_ascii("x" * 200), "x" * 200)):
            self.assertEqual(text(b"\0\0" + encoded, 2), expected)

    def test_unknown_kind_is_empty(self):
        self.assertEqual(text(b"\x02abc", 0), "")


class ExportTests(unittest.TestCase):
    def setUp(self):
        self.tracks, self.nodes = parse(sample())

    def test_tracks_across_pages_without_deleted_or_index_rows(self):
        self.assertEqual(sorted(self.tracks), [1, 2, 3])
        self.assertEqual(self.tracks[1], {"path": "/Contents/A/one.mp3", "bpm": 128.0, "key": "Fm",
                                          "anlz": "/PIONEER/USBANLZ/P001/0001/ANLZ0000.DAT"})
        self.assertEqual(self.tracks[2]["path"], "/Contents/B/dvě.mp3")
        self.assertIsNone(self.tracks[2]["bpm"])
        self.assertEqual(self.tracks[3]["bpm"], 174.5)

    def test_playlists_in_player_order_with_folders_first(self):
        rows = playlist_rows("/Volumes/DJ", self.tracks, self.nodes)
        self.assertEqual([(r["name"], r["parent"], r["folder"]) for r in rows], [
            ("Sets", "", True), ("Empty", "4", False), ("Warm Up", "4", False), ("Later", "", False)])
        self.assertEqual(rows[2]["paths"], ["/Volumes/DJ/Contents/C/three.wav", "/Volumes/DJ/Contents/A/one.mp3"])
        self.assertEqual(rows[3]["paths"], ["/Volumes/DJ/Contents/B/dvě.mp3"])

    def test_track_rows_keep_only_analyzed(self):
        self.assertEqual(sorted(track_rows("/Volumes/DJ", self.tracks), key=lambda t: t["path"]), [
            {"path": "/Volumes/DJ/Contents/A/one.mp3", "bpm": 128.0, "key": "Fm"},
            {"path": "/Volumes/DJ/Contents/C/three.wav", "bpm": 174.5}])

    def test_playlist_display_fields_without_audio_or_analysis(self):
        track = {"path": "/Contents/song.mp3", "artist": "Artist", "genre": "House",
                 "duration": 240, "bitrate": 320, "bpm": None, "key": None}
        self.assertEqual(track_rows("/Volumes/DJ", {1: track}), [
            {"path": "/Volumes/DJ/Contents/song.mp3", "artist": "Artist", "genre": "House",
             "duration": 240, "bitrate": 320}])

    def test_a_folder_inside_itself_ends(self):
        nodes = [{"id": 1, "parent": 2, "order": 0, "folder": True, "name": "a", "tracks": []},
                 {"id": 2, "parent": 1, "order": 0, "folder": True, "name": "b", "tracks": []}]
        self.assertEqual(playlist_rows("/d", {}, nodes), [])

    def test_missing_table_and_truncated_file(self):
        self.assertEqual(parse(export([])), ({}, []))
        self.assertEqual(parse(sample()[:PAGE * 3 + 10])[1], [])


def old_cue(pad, ms, loop_end=None):
    return (b"PCPT" + struct.pack(">5I", 28, 56, pad, 4, 0x10000) + struct.pack(">HH", 0xFFFF, 0xFFFF)
            + bytes([2 if loop_end else 1, 0]) + struct.pack(">HII", 1000, ms, loop_end or 0xFFFFFFFF) + bytes(16))


def new_cue(pad, ms, loop_end=None, color=0, comment=""):
    note = comment.encode("utf-16-be")
    body = (struct.pack(">I", pad) + bytes([2 if loop_end else 1, 0, 3, 0xE8])
            + struct.pack(">II", ms, loop_end or 0xFFFFFFFF) + bytes([0]) + bytes(7) + struct.pack(">HHI", 0, 0, len(note))
            + note + bytes([color, 1, 2, 3]) + bytes(20))
    return b"PCP2" + struct.pack(">II", 16, 12 + len(body)) + body


def tag(kind, header, body):
    return kind + struct.pack(">II", len(header) + 12, 12 + len(header) + len(body)) + header + body


def old_list(hot, cues):
    return tag(b"PCOB", struct.pack(">IHHi", int(hot), 0, len(cues), -1), b"".join(cues))


def new_list(hot, cues):
    return tag(b"PCO2", struct.pack(">IHH", int(hot), len(cues), 0), b"".join(cues))


def beats(*found):
    body = b"".join(struct.pack(">HHI", beat, tempo, ms) for beat, tempo, ms in found)
    return tag(b"PQTZ", struct.pack(">III", 0, 0x80000, len(found)), body)


def anlz(*tags):
    body = b"".join(tags)
    return b"PMAI" + struct.pack(">II", 28, 28 + len(body)) + bytes(16) + body


class CueTests(unittest.TestCase):
    def test_old_list_pads_memory_cues_and_loops(self):
        data = anlz(tag(b"PWAV", bytes(8), bytes(40)),
                    old_list(True, [old_cue(3, 9000), old_cue(1, 500, loop_end=4500), old_cue(9, 100)]),
                    old_list(False, [old_cue(0, 7000), old_cue(0, 200, loop_end=100)]))
        self.assertEqual(marks(data), [{"ms": 200, "kind": 0}, {"ms": 500, "kind": 1, "end": 4500},
                                       {"ms": 7000, "kind": 0}, {"ms": 9000, "kind": 3}])

    def test_new_list_wins_and_carries_colors(self):
        data = anlz(old_list(True, [old_cue(1, 111)]),
                    new_list(True, [new_cue(4, 2000, color=43, comment="drop"), new_cue(2, 1000, color=99),
                                    new_cue(5, 3000, loop_end=2000)]),
                    new_list(False, [new_cue(0, 1000, color=7)]))
        self.assertEqual(marks(data), [{"ms": 1000, "kind": 0}, {"ms": 1000, "kind": 2},
                                       {"ms": 2000, "kind": 5, "color": 43}])

    def test_empty_new_list_falls_back_to_old(self):
        data = anlz(new_list(True, []), old_list(True, [old_cue(2, 640)]))
        self.assertEqual(marks(data), [{"ms": 640, "kind": 2}])

    def test_not_an_analysis_file(self):
        self.assertEqual(marks(b"nope" + bytes(40)), [])
        self.assertEqual(marks(b""), [])

    def test_entries_match_pyrekordbox_layout(self):
        try:
            from pyrekordbox.anlz.structs import AnlzCuePoint, AnlzCuePoint2
        except ImportError:
            self.skipTest("pyrekordbox is not installed")
        old = AnlzCuePoint.parse(old_cue(3, 9000, loop_end=9500))
        self.assertEqual((old.hot_cue, old.time, old.loop_time, str(old.type)), (3, 9000, 9500, "loop"))
        new = AnlzCuePoint2.parse(new_cue(4, 2000, color=43, comment="drop"))
        self.assertEqual((new.hot_cue, new.time, new.color_code, new.comment), (4, 2000, 43, "drop"))


class DriveTests(unittest.TestCase):
    def test_grid_from_dat_and_cues_from_ext(self):
        with tempfile.TemporaryDirectory() as drive:
            folder = os.path.join(drive, "PIONEER", "USBANLZ", "P001", "0001")
            os.makedirs(folder)
            os.makedirs(os.path.join(drive, "PIONEER", "rekordbox"))
            with open(os.path.join(folder, "ANLZ0000.DAT"), "wb") as f:
                f.write(anlz(beats((1, 12000, 250), (2, 12000, 750), (3, 12000, 1250)),
                             old_list(True, [old_cue(1, 111)])))
            with open(os.path.join(folder, "ANLZ0000.EXT"), "wb") as f:
                f.write(anlz(new_list(True, [new_cue(1, 250, color=8)])))
            with open(os.path.join(drive, "PIONEER", "rekordbox", "export.pdb"), "wb") as f:
                f.write(sample())
            tracks, _ = read_export(drive)
            self.assertEqual(cue_rows(drive, tracks), [{
                "path": os.path.join(drive, "Contents/A/one.mp3"),
                "marks": [{"ms": 250, "kind": 1, "color": 8}], "grid": [[0.25, 120.0, 3, 1]]}])
            os.remove(os.path.join(folder, "ANLZ0000.EXT"))
            self.assertEqual(analysis(os.path.join(folder, "ANLZ0000.DAT"))[0], [{"ms": 111, "kind": 1}])

    def test_drive_without_export(self):
        from modulr.rekordbox.usb import Unreadable
        with tempfile.TemporaryDirectory() as drive, self.assertRaises(Unreadable):
            read_export(drive)


class MySettingsTests(unittest.TestCase):
    def test_settings_folder_supports_both_libraries_and_hidden_exports(self):
        from modulr.rekordbox.my_settings import settings_folder

        with tempfile.TemporaryDirectory() as drive:
            with self.assertRaises(ValueError):
                settings_folder(drive)
            for directory, name in [(".PIONEER", "export.pdb"), ("PIONEER", "exportLibrary.db")]:
                folder = Path(drive) / directory
                library = folder / "rekordbox" / name
                library.parent.mkdir(parents=True)
                library.touch()
                self.assertEqual(settings_folder(drive), folder)

    def test_failed_settings_write_restores_originals_and_removes_new_files(self):
        from modulr.rekordbox.my_settings import replace_files

        with tempfile.TemporaryDirectory() as root:
            drive, backup, staging = (Path(root) / name for name in ("drive", "backup", "staging"))
            for folder in (drive, backup, staging):
                folder.mkdir()
            player = drive / "MYSETTING.DAT"
            player.write_bytes(b"original")
            files = {"MYSETTING.DAT": b"edited", "MYSETTING2.DAT": b"new", "DJMMYSETTING.DAT": b"mixer"}
            replace = os.replace

            def fail_mixer(source, target):
                if target.name == "DJMMYSETTING.DAT":
                    raise OSError("Write failed")
                replace(source, target)

            with patch.object(os, "replace", side_effect=fail_mixer), self.assertRaisesRegex(OSError, "Write failed"):
                replace_files(files, drive, backup, staging)
            self.assertEqual(list(drive.iterdir()), [player])
            self.assertEqual(player.read_bytes(), b"original")
            self.assertEqual((backup / player.name).read_bytes(), b"original")

    def test_local_profile_updates_performance_decks(self):
        try:
            from pyrekordbox.mysettings.file import FILES
        except ImportError:
            self.skipTest("pyrekordbox unavailable")
        from modulr.rekordbox import my_settings as settings

        saved = settings.profile({"MYSETTING.DAT": FILES["MYSETTING.DAT"]().build()})
        with tempfile.TemporaryDirectory() as root, patch.object(settings, "rekordbox_running", return_value=False), \
                patch.object(settings, "SETTINGS_JSON", Path(root) / "settings.json"):
            play = Path(root) / "PlaySettings.xml"
            prefs = Path(root) / "rekordbox3.settings"
            original = (b'<PROPERTIES>\r\n  <VALUE name="TempoRange0" val="10"/>'
                        b'<VALUE name="Vinyl3" val="1"/><VALUE name="Tempo0" val="0.0"/></PROPERTIES>')
            play.write_bytes(original)
            prefs.write_bytes(b'<PROPERTIES><VALUE name="Player0_MasterTempo" val="0"/>'
                              b'<VALUE name="Player4_Quantize" val="1"/>'
                              b'<VALUE name="AutoCueEnableDeck2" val="0"/></PROPERTIES>')
            result = settings.apply_profile(saved["files"], {"tempo_range": "six", "jog_mode": "cdj",
                                            "master_tempo": "on", "quantize": "off", "auto_cue": "on"})
            self.assertEqual((Path(result["backup"]) / play.name).read_bytes(), original)
            self.assertEqual(play.read_bytes(), original.replace(b'"10"', b'"6"').replace(b'"1"', b'"0"'))
            self.assertEqual(prefs.read_bytes(), b'<PROPERTIES><VALUE name="Player0_MasterTempo" val="1"/>'
                             b'<VALUE name="Player4_Quantize" val="0"/>'
                             b'<VALUE name="AutoCueEnableDeck2" val="1"/></PROPERTIES>')
            self.assertEqual(result["performance"], 5)

    def test_shared_waveform_colour_and_unsupported_preferences(self):
        from modulr.rekordbox.my_settings import performance_settings, update_preferences

        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "rekordbox3.settings"
            path.write_bytes(b'<PROPERTIES><VALUE name="ColorType" val="3"/></PROPERTIES>')
            for colour, code in [("Blue", 0), ("RGB", 1), ("3Band", 3)]:
                settings = performance_settings({"beat_jump_beat_value": "half"}, colour)
                data, count = update_preferences(path, settings[path.name])
                self.assertEqual(count, 1)
                self.assertIn(f'name="ColorTypeV600" val="{code}"'.encode(), data)
                self.assertIn(b'name="ColorType" val="3"', data)
                path.write_bytes(data)
                self.assertEqual(update_preferences(path, settings[path.name]), (None, 1))
            path.write_bytes(b"<PROPERTIES>")
            with self.assertRaises(ValueError):
                update_preferences(path, settings[path.name])

    def test_edit_player_and_mixer_keeps_other_files_intact(self):
        try:
            from pyrekordbox.mysettings.file import FILES
        except ImportError:
            self.skipTest("pyrekordbox unavailable")
        from modulr.rekordbox.my_settings import SECTIONS, edited_files, profile
        original = {name: FILES[name]().build() for name in SECTIONS}
        saved = profile(original)
        self.assertIn("rekordbox", saved["choices"]["hotcue_autoload"])
        self.assertEqual(edited_files(saved["files"], {}), original)
        changed = edited_files(saved["files"], {"auto_cue": "off", "mic_low_cut": "off"})
        self.assertEqual(changed["MYSETTING2.DAT"], original["MYSETTING2.DAT"])
        parsed = profile(changed)
        self.assertEqual(parsed["player"]["auto_cue"], "off")
        self.assertEqual(parsed["mixer"]["mic_low_cut"], "off")
        with self.assertRaises(ValueError):
            edited_files(saved["files"], {"auto_cue": "invalid"})


if __name__ == "__main__":
    unittest.main()
