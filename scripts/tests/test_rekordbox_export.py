"""Tests for modulr.rekordbox.export, against a library built in a temporary folder.
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_export
"""
import os
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing
from pathlib import Path

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.export import (
    LAST_PLAYLIST,
    analysis_files,
    analysis_path,
    compose,
    device_path,
    export,
    path_tag,
    rehome,
    remove_playlists,
)
from modulr.rekordbox.grids import beats, tag
from modulr.rekordbox.reader import fold
from modulr.rekordbox.usb import analysis, on_drive, parse, playlist_rows, read_export, read_library, tags

from tests.fakes import write_wav
from tests.test_rekordbox_devicesql import blank

try:
    from pyrekordbox.onelibrary import OneLibrary, models
except ImportError:
    OneLibrary = None

MARKS = [{"ms": 500, "kind": 0}, {"ms": 1000, "kind": 1, "color": 43, "rgb": 0xFF376F},
         {"ms": 4000, "kind": 2, "end": 8000, "color": 8, "rgb": 0x45ACDB}, {"ms": 9000, "kind": 9}]
GRID = [[0.25, 120.0, 8, 3]]
STRAY_ANALYSIS = "/PIONEER/USBANLZ/P123/000ABCDE/ANLZ0000.DAT"


class FakeTags:
    def __init__(self, artist="Some/Artist", album=None, genre="Techno"):
        self.frames = {"album": album, "genre": genre}
        self.artist = artist

    def read_artist(self, path):
        return self.artist

    def read_title(self, path):
        return "A Title"

    def read_pair(self, path):
        return "Fm", 140.0

    def read_frame(self, path, frame):
        return self.frames.get(frame)


class AnalysisTests(unittest.TestCase):
    def write(self, folder, files):
        for ext, data in files.items():
            with open(os.path.join(folder, "ANLZ0000." + ext), "wb") as f:
                f.write(data)
        return os.path.join(folder, "ANLZ0000.DAT")

    def test_cues_and_grid_read_back_as_they_went_in(self):
        with tempfile.TemporaryDirectory() as folder:
            dat = self.write(folder, analysis_files("/Contents/a/b/c.mp3", MARKS, GRID))
            cues, grid = analysis(dat)
        self.assertEqual(cues, [{k: v for k, v in m.items() if k != "rgb"} for m in MARKS])
        self.assertEqual(grid, GRID)

    def test_old_cue_list_alone_carries_the_cues(self):
        with tempfile.TemporaryDirectory() as folder:
            files = analysis_files("/Contents/a/b/c.mp3", MARKS, GRID)
            dat = self.write(folder, {"DAT": files["DAT"]})
            cues, _ = analysis(dat)
        self.assertEqual([(c["kind"], c["ms"], c.get("end")) for c in cues],
                         [(m["kind"], m["ms"], m.get("end")) for m in MARKS])

    def test_beats_count_round_the_bar(self):
        self.assertEqual([b[0] for b in beats(GRID)], [3, 4, 1, 2, 3, 4, 1, 2])
        self.assertEqual(list(beats(GRID))[1], (4, 12000, 750))

    def test_waveforms_are_carried_and_the_source_grid_fills_in(self):
        wave_tag = tag(b"PWAV", b"\0\0\0\x02\0\x01\0\0", b"\x01\x02")
        source = {"DAT": compose([path_tag("/old"), tag(b"PQTZ", b"\0" * 12), wave_tag]),
                  "2EX": compose([path_tag("/old"), tag(b"PWV6", b"\0" * 8, b"\x05")])}
        files = analysis_files("/Contents/a/b/c.mp3", [], [], source)
        kinds = [kind for kind, *_ in tags(files["DAT"])]
        self.assertEqual(kinds, [b"PPTH", b"PQTZ", b"PWAV", b"PCOB", b"PCOB"])
        self.assertEqual([kind for kind, *_ in tags(files["2EX"])], [b"PPTH", b"PWV6", b"PVDI"])
        self.assertEqual(files["2EX"][-24:], bytes.fromhex("505644490000001800000018000004005622000100000000"))
        self.assertNotIn("2EX", analysis_files("/Contents/a/b/c.mp3", [], []))

    def test_device_tag_order_and_vocal_data(self):
        vocal = tag(b"PVDI", bytes.fromhex("000004005622000100000002"), b"\x01\x02")
        source = {
            "DAT": compose([tag(k, b"") for k in (b"PWV2", b"PWAV", b"PVBR")]),
            "EXT": compose([tag(k, b"") for k in (b"PSSI", b"PWV4", b"PWV5", b"PQT2", b"PWV3")]),
            "2EX": compose([vocal, tag(b"PWVC", b""), tag(b"PWV6", b""), tag(b"PWV7", b"")]),
        }
        files = analysis_files("/Contents/a/b/c.mp3", MARKS, GRID, source)
        expected = {
            "DAT": b"PPTH PVBR PQTZ PWAV PWV2 PCOB PCOB",
            "EXT": b"PPTH PWV3 PCOB PCOB PCO2 PCO2 PQT2 PWV5 PWV4 PSSI",
            "2EX": b"PPTH PWV7 PWV6 PWVC PVDI",
        }
        for ext, order in expected.items():
            self.assertEqual([kind for kind, *_ in tags(files[ext])], order.split())
        self.assertTrue(files["2EX"].endswith(vocal))

    def test_files_parse_with_pyrekordbox(self):
        try:
            from pyrekordbox.anlz import AnlzFile
        except ImportError:
            self.skipTest("pyrekordbox is not installed")
        files = analysis_files("/Contents/a/b/c.mp3", MARKS, GRID)
        for ext in ("DAT", "EXT"):
            parsed = AnlzFile.parse(files[ext])
            self.assertEqual(parsed.get_tag("PPTH").get(), "/Contents/a/b/c.mp3")
        extended = [e for t in AnlzFile.parse(files["EXT"]).getall_tags("PCO2") for e in t.struct.content.entries]
        self.assertEqual([(e.hot_cue, e.time, e.color_code) for e in extended],
                         [(1, 1000, 43), (2, 4000, 8), (8, 9000, 0), (0, 500, 0)])


class PathTests(unittest.TestCase):
    def test_device_path_uses_safe_names(self):
        self.assertEqual(device_path("a:b.mp3", "Some/Artist", None), "/Contents/Some_Artist/UnknownAlbum/a_b.mp3")
        self.assertEqual(device_path("a.mp3", " ", "LP."), "/Contents/UnknownArtist/LP/a.mp3")

    def test_analysis_path_is_the_folder_rekordbox_gives_the_track(self):
        for path, folder in (("/Contents/Leo Portela/Bon Vibrant - Leo Portela.flac", "P00E/000281CE"),
                             ("/Contents/Daniela Cast/Jazzy - Daniela Cast.flac", "P00A/0000CC9C")):
            self.assertEqual(analysis_path("PIONEER", path, set()), f"/PIONEER/USBANLZ/{folder}/ANLZ0000.DAT")

    def test_analysis_path_moves_off_a_taken_folder(self):
        first = analysis_path("PIONEER", "/Contents/a/b/c.mp3", set())
        self.assertRegex(first, r"^/PIONEER/USBANLZ/P[0-9A-F]{3}/[0-9A-F]{8}/ANLZ0000\.DAT$")
        self.assertNotEqual(analysis_path("PIONEER", "/Contents/a/b/c.mp3", {first}), first)


    def test_a_half_moved_analysis_folder_is_finished(self):
        with tempfile.TemporaryDirectory() as drive:
            old, new = STRAY_ANALYSIS, "/PIONEER/USBANLZ/P001/00000001/ANLZ0000.DAT"
            for path in (new, old[:-3] + "EXT"):
                os.makedirs(os.path.dirname(drive + path), exist_ok=True)
                with open(drive + path, "wb") as f:
                    f.write(b"x")
            rehome(drive, old, new)
            self.assertEqual(sorted(os.listdir(os.path.dirname(drive + new))), ["ANLZ0000.DAT", "ANLZ0000.EXT"])
            self.assertFalse(os.path.exists(os.path.dirname(drive + old)))
            rehome(drive, old, new)


@unittest.skipIf(OneLibrary is None, "pyrekordbox is not installed")
class ExportTests(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.drive = os.path.join(self.work.name, "drive")
        os.makedirs(os.path.join(self.drive, "PIONEER", "rekordbox"))
        self.library = os.path.join(self.drive, "PIONEER", "rekordbox", "exportLibrary.db")
        from sqlalchemy import create_engine
        engine = create_engine(f"sqlite:///{self.library}")
        # rekordbox's own tables allow empty columns that pyrekordbox's models mark as required.
        for table in models.Base.metadata.tables.values():
            for column in table.columns:
                column.nullable = column.nullable or not column.primary_key
        models.Base.metadata.create_all(engine)
        engine.dispose()
        db = OneLibrary(self.library, unlock=False)
        db.add_property(my_tag_master_dbid=1)
        db.commit()
        db.close()
        self.tracks = [self.audio("one.wav"), self.audio("two.wav")]

    def audio(self, name):
        return write_wav(self.work.name, name)

    def run_export(self, playlists, order=(), **options):
        return export({"drive": self.drive, "playlists": playlists, "order": list(order)}, backup_dir=os.path.join(self.work.name, "backups"),
                      tags_io=FakeTags(), unlock=False, **{"running": lambda: False, **options})

    def playlist(self, name, paths, folder=()):
        return {"name": name, "folder": list(folder),
                "tracks": [{"path": p, "bpm": 128.5, "key": "Am", "marks": MARKS, "grid": GRID} for p in paths]}

    def test_a_rekordbox_track_takes_its_id_and_artwork(self):
        from sqlalchemy import text
        artwork = os.path.join(self.work.name, "artwork.jpg")
        for size in ("", "_s", "_m"):
            with open(os.path.join(self.work.name, f"artwork{size}.jpg"), "wb") as f:
                f.write(size.encode())
        source = dict(analysis_files("/old", [], GRID), id=4242, artwork=artwork)
        export({"drive": self.drive, "rekordbox": True, "playlists": [self.playlist("Solo", self.tracks[:1])]},
               backup_dir=os.path.join(self.work.name, "backups"), tags_io=FakeTags(), unlock=False,
               analysis_of=lambda paths: {fold(self.tracks[0]): source}, running=lambda: False)
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        content = db.query(models.Content).first()
        self.assertEqual(content.masterContentId, 4242)
        path = db.session.execute(text("SELECT path FROM image WHERE image_id = :id"), {"id": content.image_id}).scalar()
        small = os.path.join(self.drive, path.lstrip("/"))
        with open(small, "rb") as f:
            self.assertEqual(f.read(), b"_s")
        with open(small[:-4] + "_m.jpg", "rb") as f:
            self.assertEqual(f.read(), b"_m")

    def test_tracks_playlists_and_folders_land_on_the_drive(self):
        out = self.run_export([self.playlist("Warm Up", self.tracks, ["Sets", "2026"]),
                               self.playlist("Solo", self.tracks[:1])])
        self.assertEqual((out.get("error"), out["playlists"], out["tracks"], out["copied"]), (None, 2, 2, 2))
        self.assertTrue(os.path.exists(out["backup"]))
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        rows = {c.fileName: c for c in db.get_content()}
        one = rows["one.wav"]
        self.assertEqual((one.path, one.title, one.bpmx100, one.length, one.fileType),
                         ("/Contents/Some_Artist/UnknownAlbum/one.wav", "A Title", 12850, 1, 11))
        self.assertEqual(db.query(models.Key).filter_by(key_id=one.key_id).one().name, "Am")
        self.assertTrue(os.path.exists(os.path.join(self.drive, one.path.lstrip("/"))))
        cues, grid = analysis(os.path.join(self.drive, one.analysisDataFilePath.lstrip("/")))
        self.assertEqual((len(cues), grid), (len(MARKS), GRID))
        by_name = {p.name: p for p in db.get_playlist()}
        self.assertEqual(by_name["2026"].playlist_id_parent, by_name["Sets"].playlist_id)
        self.assertEqual(by_name["Warm Up"].playlist_id_parent, by_name["2026"].playlist_id)
        warm = db.query(models.PlaylistContent).filter_by(playlist_id=by_name["Warm Up"].playlist_id)
        self.assertEqual([r.content_id for r in warm.order_by(models.PlaylistContent.sequenceNo)],
                         [one.content_id, rows["two.wav"].content_id])
        self.assertEqual(db.get_property().one().numberOfContents, 2)

    def test_export_pdb_ends_up_holding_what_the_library_holds(self):
        folder = os.path.dirname(self.library)
        old, core = os.path.join(folder, "export.pdb"), os.path.join(folder, "exportSyncCore.db")
        with open(old, "wb") as f:
            f.write(blank())
        with open(core, "wb") as f:
            f.write(b"baseline")
        with open(core + "-wal", "wb") as f:
            f.write(b"journal")
        out = self.run_export([self.playlist("Warm Up", self.tracks, ["Sets"]), self.playlist("Solo", self.tracks[:1])])
        with open(old, "rb") as f:
            tracks, nodes = parse(f.read())
        wanted_tracks, wanted_nodes = read_library(self.library, unlock=False)
        key = lambda found: sorted((n["id"], n["parent"], n["order"], n["name"], tuple(n["tracks"])) for n in found)
        self.assertEqual((tracks, key(nodes)), (wanted_tracks, key(wanted_nodes)))
        with open(core, "rb") as f, open(self.library, "rb") as g:
            self.assertEqual(f.read(), g.read())
        self.assertTrue(os.path.exists(out["backup"] + ".pdb") and os.path.exists(out["backup"] + ".synccore"))
        remove_playlists({"drive": self.drive, "remove": [{"name": "Solo", "folder": []}]},
                         backup_dir=os.path.join(self.work.name, "backups"), unlock=False, running=lambda: False)
        with open(old, "rb") as f:
            self.assertNotIn("Solo", [n["name"] for n in parse(f.read())[1]])
        self.assertNotIn("Solo", [n["name"] for n in read_library(core, unlock=False)[1]])
        self.assertFalse(os.path.exists(core + "-wal"))

    def test_nothing_is_written_while_rekordbox_is_open(self):
        out = self.run_export([self.playlist("Solo", self.tracks[:1])], running=lambda: True)
        self.assertIn("Close rekordbox", out["error"])

    def test_fields_without_a_value_are_stored_as_rekordbox_stores_them(self):
        self.run_export([self.playlist("Warm Up", self.tracks, ["Sets"])])
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        one = db.get_content().first()
        self.assertEqual((one.titleForSearch, one.artist_id_remixer, one.album_id, one.label_id), ("", 0, 0, 0))
        self.assertEqual({p.image_id for p in db.get_playlist()}, {0})
        self.assertEqual({a.nameForSearch for a in db.query(models.Artist)}, {""})

    def test_repeat_export_skips_identical_analysis_and_playlist_rows(self):
        playlist = self.playlist("Warm Up", self.tracks)
        source = {"2EX": compose([tag(b"PWV7", b"", b"wave")])}

        def send():
            result = export({"drive": self.drive, "rekordbox": True, "playlists": [playlist]},
                            backup_dir=os.path.join(self.work.name, "backups"), tags_io=FakeTags(),
                            analysis_of=lambda paths: {fold(p): source for p in paths},
                            unlock=False, running=lambda: False)
            self.assertNotIn("error", result)

        send()
        with closing(sqlite3.connect(self.library)) as db:
            db.execute("CREATE TRIGGER no_delete BEFORE DELETE ON playlist_content "
                       "BEGIN SELECT RAISE(ABORT, 'Unexpected playlist rewrite'); END")
        paths = list(Path(self.drive).rglob("ANLZ0000.*"))
        self.assertEqual(len(paths), 6)
        for path in paths:
            os.utime(path, (1, 1))
        before = {p: (p.stat().st_mtime_ns, p.read_bytes()) for p in paths}
        send()
        self.assertEqual({p: (p.stat().st_mtime_ns, p.read_bytes()) for p in paths}, before)

        paths[0].unlink()
        paths[1].write_bytes(b"!" + before[paths[1]][1][1:])
        paths[2].write_bytes(before[paths[2]][1] + b"!")
        send()
        for path in paths:
            self.assertEqual(path.read_bytes(), before[path][1])

    def test_reordering_existing_tracks_updates_both_libraries(self):
        pdb = Path(self.library).with_name("export.pdb")
        pdb.write_bytes(blank())
        for paths in (self.tracks, self.tracks[::-1]):
            result = self.run_export([self.playlist("Warm Up", paths)])
            self.assertNotIn("error", result)
            for tracks, nodes in (parse(pdb.read_bytes()), read_library(self.library, unlock=False)):
                warm = next(node for node in nodes if node["name"] == "Warm Up")
                self.assertEqual([os.path.basename(tracks[i]["path"]) for i in warm["tracks"]],
                                 [os.path.basename(p) for p in paths])

    def test_exporting_again_refills_the_playlist_without_copying(self):
        self.run_export([self.playlist("Warm Up", self.tracks)])
        out = self.run_export([self.playlist("Warm Up", self.tracks[1:])])
        self.assertEqual((out["copied"], out["tracks"]), (0, 1))
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        self.assertEqual(db.get_content().count(), 2)
        self.assertEqual(db.get_playlist().count(), 1)
        self.assertEqual(db.get_playlist_content().count(), 1)

    def test_changed_artist_and_filename_reuse_audio_and_analysis(self):
        before = self.audio("Disclosure feat. London Grammar - Help [Am, 128].wav")
        after = self.audio("help_Am_128.wav")
        self.run_export([self.playlist("Original", [before])])
        playlist = self.playlist("Again", [after])
        playlist["tracks"] = [{"path": after}]
        result = export({"drive": self.drive, "playlists": [playlist]},
                        backup_dir=os.path.join(self.work.name, "backups"),
                        tags_io=FakeTags("Disclosure, London Grammar"), unlock=False,
                        free=lambda _: 0, running=lambda: False)
        self.assertEqual(result.get("copied"), 0, result)
        rows, nodes = read_library(self.library, unlock=False)
        self.assertEqual(len(rows), 1)
        self.assertEqual([node["tracks"] for node in nodes], [list(rows), list(rows)])
        row = next(iter(rows.values()))
        self.assertTrue(row["path"].endswith(os.path.basename(before)))
        cues, grid = analysis(on_drive(self.drive, row["anlz"]))
        self.assertEqual((len(cues), grid), (len(MARKS), GRID))

    def test_two_names_in_one_export_share_one_playlist_entry(self):
        renamed = self.audio("one [Am, 128].wav")
        result = self.run_export([self.playlist("Set", [self.tracks[0], renamed])])
        self.assertEqual((result["tracks"], result["copied"]), (1, 1))
        rows, nodes = read_library(self.library, unlock=False)
        self.assertEqual(nodes[0]["tracks"], list(rows))

    def test_same_destination_keeps_distinct_recordings(self):
        pdb = Path(self.library).with_name("export.pdb")
        pdb.write_bytes(blank())
        first = Path(self.tracks[0])
        second = first.parent / "other" / first.name
        second.parent.mkdir()
        second.write_bytes(first.read_bytes()[:-2] + bytes([0, 64]))
        for paths, copies in [([first, second], 2), ([second, first], 0)]:
            result = self.run_export([self.playlist("Set", list(map(str, paths)))])
            self.assertEqual((result["tracks"], result["copied"]), (2, copies))
            for rows, nodes in (parse(pdb.read_bytes()), read_library(self.library, unlock=False)):
                self.assertEqual(len(rows), 2)
                self.assertEqual(len({row["anlz"] for row in rows.values()}), 2)
                audio = [Path(on_drive(self.drive, rows[i]["path"])) for i in nodes[0]["tracks"]]
                self.assertEqual([file.read_bytes() for file in audio], [file.read_bytes() for file in paths])

    def test_different_audio_with_the_same_title_stays_separate(self):
        different = self.audio("one [Am, 128].wav")
        with open(different, "r+b") as audio:
            audio.seek(-2, os.SEEK_END)
            audio.write(b"\x00\x40")
        self.run_export([self.playlist("First", [self.tracks[0]])])
        result = self.run_export([self.playlist("Second", [different])])
        self.assertEqual(result["copied"], 1)
        rows, _ = read_library(self.library, unlock=False)
        self.assertEqual(len(rows), 2)

    def test_missing_analysis_outside_export_only_reconnects_the_matching_file(self):
        self.run_export([self.playlist("Original", self.tracks)])
        db = OneLibrary(self.library, unlock=False)
        one = db.get_content().first()
        right, ident = one.analysisDataFilePath, one.content_id
        one.analysisDataFilePath = STRAY_ANALYSIS
        db.commit()
        db.close()
        dat = Path(on_drive(self.drive, right))
        original = dat.read_bytes()
        other = self.playlist("Other", self.tracks[1:])
        for data, expected in [(compose([path_tag("/different.wav")]), STRAY_ANALYSIS), (original, right)]:
            dat.write_bytes(data)
            self.assertNotIn("error", self.run_export([other]))
            self.assertEqual(read_library(self.library, unlock=False)[0][ident]["anlz"], expected)
            self.assertEqual(dat.read_bytes(), data)

    def test_exporting_again_moves_analysis_to_the_folder_rekordbox_expects(self):
        folder = os.path.dirname(self.library)
        with open(os.path.join(folder, "export.pdb"), "wb") as f:
            f.write(blank())
        self.run_export([self.playlist("Warm Up", self.tracks)])
        db = OneLibrary(self.library, unlock=False)
        one = db.get_content().first()
        right = one.analysisDataFilePath
        rehome(self.drive, right, STRAY_ANALYSIS)
        one.analysisDataFilePath = STRAY_ANALYSIS
        db.commit()
        db.close()
        self.run_export([self.playlist("Warm Up", self.tracks)])
        tracks, _ = read_library(self.library, unlock=False)
        with open(os.path.join(folder, "export.pdb"), "rb") as f:
            self.assertEqual(parse(f.read())[0], tracks)
        self.assertIn(right, [t["anlz"] for t in tracks.values()])
        moved = on_drive(self.drive, right)
        self.assertTrue(os.path.exists(moved) and os.path.exists(moved[:-3] + "EXT"))
        self.assertFalse(os.path.exists(os.path.dirname(on_drive(self.drive, STRAY_ANALYSIS))))

    def test_a_playlist_filed_in_a_folder_moves_instead_of_doubling(self):
        self.run_export([self.playlist("Solo", self.tracks[:1]), self.playlist("Other", self.tracks)])
        self.run_export([self.playlist("Solo", self.tracks, ["Sets"])])
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        by_name = {p.name: p for p in db.get_playlist()}
        self.assertEqual(db.query(models.Playlist).filter_by(name="Solo").count(), 1)
        self.assertEqual(by_name["Solo"].playlist_id_parent, by_name["Sets"].playlist_id)
        self.assertEqual(db.query(models.PlaylistContent).filter_by(playlist_id=by_name["Solo"].playlist_id).count(), 2)
        top = db.query(models.Playlist).filter_by(playlist_id_parent=0).order_by(models.Playlist.sequenceNo)
        self.assertEqual([(p.name, p.sequenceNo) for p in top], [("Other", 1), ("Sets", 2)])

    def test_stray_copies_of_an_exported_playlist_are_removed(self):
        self.run_export([self.playlist("Solo", self.tracks), self.playlist("Other", self.tracks[:1])])
        db = OneLibrary(self.library, unlock=False)
        folder = db.add_playlist_folder("Old")
        copy = db.add_playlist("Solo", parent_id=folder.playlist_id)
        for number, content in enumerate(db.get_content(), 1):
            db.add_playlist_content(copy.playlist_id, content.content_id, seq=number)
        db.add_playlist("Other", parent_id=folder.playlist_id)
        db.commit()
        db.close()
        out = self.run_export([self.playlist("Solo", self.tracks, ["Sets"]), self.playlist("Other", self.tracks[:1])])
        self.assertEqual(out["removed"], 3)
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        solo = db.query(models.Playlist).filter_by(name="Solo").one()
        self.assertEqual(db.query(models.Playlist).filter_by(playlist_id=solo.playlist_id_parent).one().name, "Sets")
        self.assertEqual(db.query(models.Playlist).filter_by(name="Other").count(), 1)

    def test_repeats_of_a_playlist_that_is_not_exported_are_removed(self):
        class TitledByFile(FakeTags):
            def read_title(self, path):
                return os.path.basename(path)

        def run():
            return export({"drive": self.drive, "playlists": [self.playlist("Solo", self.tracks)]},
                          backup_dir=os.path.join(self.work.name, "backups"), tags_io=TitledByFile(), unlock=False,
                          running=lambda: False)

        run()
        db = OneLibrary(self.library, unlock=False)
        first, second = [c.content_id for c in db.get_content()][:2]
        folder = db.add_playlist_folder("Old").playlist_id
        for name, parent, held in (("Same", 0, [first]), ("Same", folder, [first]), ("Same", folder, []),
                                   ("Apart", 0, [first]), ("Apart", folder, [second])):
            playlist = db.add_playlist(name, parent_id=parent)
            for number, content_id in enumerate(held, 1):
                db.add_playlist_content(playlist.playlist_id, content_id, seq=number)
        db.commit()
        db.close()
        self.assertEqual(run()["removed"], 2)
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        self.assertEqual(db.query(models.Playlist).filter_by(name="Same").count(), 1)
        self.assertEqual(db.query(models.Playlist).filter_by(name="Apart").count(), 2)

    def top_level(self):
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        top = db.query(models.Playlist).filter_by(playlist_id_parent=0).order_by(models.Playlist.sequenceNo)
        return [(p.name, p.sequenceNo) for p in top]

    def test_a_playlist_exported_alone_takes_its_place_in_the_given_order(self):
        self.run_export([self.playlist("Solo", self.tracks[:1]), self.playlist("Deep", self.tracks, ["Sets"])])
        order = [{"folder": [], "items": [["f", "Sets"], ["p", "Late"], ["p", "Solo"], ["p", "Unsent"]]}]
        self.run_export([self.playlist("Late", self.tracks)], order)
        self.assertEqual(self.top_level(), [("Sets", 0), ("Late", 1), ("Solo", 2)])

    def test_a_playlist_only_the_drive_has_keeps_its_slot(self):
        self.run_export([self.playlist("Theirs", self.tracks[:1]), self.playlist("Solo", self.tracks[:1])])
        order = [{"folder": [], "items": [["p", "Late"], ["p", "Solo"]]}]
        self.run_export([self.playlist("Late", self.tracks)], order)
        self.assertEqual(self.top_level(), [("Theirs", 0), ("Late", 1), ("Solo", 2)])

    def test_the_cue_analysis_playlist_follows_an_ordered_level_without_a_gap(self):
        db = OneLibrary(self.library, unlock=False)
        db.add_playlist(LAST_PLAYLIST)
        db.commit()
        db.close()
        order = [{"folder": [], "items": [["p", "Other"], ["p", "Solo"]]}]
        self.run_export([self.playlist("Solo", self.tracks[:1]), self.playlist("Other", self.tracks)], order)
        self.assertEqual(self.top_level(), [("Other", 0), ("Solo", 1), (LAST_PLAYLIST, 2)])

    def test_the_cue_analysis_playlist_stays_at_the_bottom(self):
        db = OneLibrary(self.library, unlock=False)
        db.add_playlist(LAST_PLAYLIST)
        db.commit()
        db.close()
        self.run_export([self.playlist("Solo", self.tracks[:1]), self.playlist("Other", self.tracks)])
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        top = db.query(models.Playlist).filter_by(playlist_id_parent=0).order_by(models.Playlist.sequenceNo)
        self.assertEqual([p.name for p in top], ["Solo", "Other", LAST_PLAYLIST])

    def test_the_usb_reader_lists_what_the_export_wrote(self):
        self.run_export([self.playlist("Warm Up", self.tracks, ["Sets"]), self.playlist("Solo", self.tracks[:1])])
        tracks, nodes = read_export(self.drive, unlock=False)
        rows = playlist_rows(self.drive, tracks, nodes)
        self.assertEqual([(r["name"], r["folder"], len(r["paths"])) for r in rows],
                         [("Sets", True, 0), ("Warm Up", False, 2), ("Solo", False, 1)])
        self.assertEqual(rows[1]["parent"], rows[0]["id"])
        self.assertTrue(all(os.path.exists(path) for path in rows[1]["paths"]))
        self.assertEqual({(t["bpm"], t["key"]) for t in tracks.values()}, {(128.5, "Am")})

    def test_a_playlist_is_removed_from_its_folder_only(self):
        self.run_export([self.playlist("Solo", self.tracks, ["Sets"]), self.playlist("Other", self.tracks[:1], ["Sets"]),
                         self.playlist("Top", self.tracks)])
        backups = os.path.join(self.work.name, "backups")
        out = remove_playlists({"drive": self.drive, "remove": [{"name": "Solo", "folder": ["Sets"]},
                                                                {"name": "Top", "folder": ["Nowhere"]}]},
                               backup_dir=backups, unlock=False, running=lambda: False)
        self.assertEqual(out["gone"], 1)
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        left = db.query(models.Playlist).filter_by(attribute=0).order_by(models.Playlist.name)
        self.assertEqual([(p.name, p.sequenceNo) for p in left], [("Other", 1), ("Top", 2)])
        self.assertEqual(db.query(models.Content).count(), 2)
        self.assertFalse(os.path.exists(os.path.join(self.drive, "Nowhere")))

    def test_bpm_and_key_fall_back_to_the_file_tags(self):
        self.run_export([{"name": "Bare", "tracks": [{"path": self.tracks[0]}]}])
        db = OneLibrary(self.library, unlock=False)
        self.addCleanup(db.close)
        one = db.get_content().one()
        self.assertEqual((one.bpmx100, db.query(models.Key).filter_by(key_id=one.key_id).one().name), (14000, "Fm"))

    def test_a_missing_file_is_reported_and_left_out(self):
        out = self.run_export([self.playlist("Warm Up", self.tracks + ["/nowhere/gone.mp3"])])
        self.assertEqual((out["tracks"], out["missing"]), (2, ["/nowhere/gone.mp3"]))

    def test_a_full_drive_is_refused_before_anything_is_written(self):
        out = self.run_export([self.playlist("Warm Up", self.tracks)], free=lambda drive: 10)
        self.assertIn("Not enough space", out["error"])
        self.assertFalse(os.path.exists(os.path.join(self.drive, "Contents")))
        self.assertFalse(os.path.exists(os.path.join(self.work.name, "backups")))

    def test_a_drive_with_only_the_older_library_is_refused(self):
        os.remove(self.library)
        with open(os.path.join(os.path.dirname(self.library), "export.pdb"), "wb") as f:
            f.write(blank())
        self.assertIn("no rekordbox library", self.run_export([])["error"])


if __name__ == "__main__":
    unittest.main()
