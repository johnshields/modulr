"""Tests for modulr.rekordbox.devicesql, against an empty export.pdb built here.
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_devicesql
"""
import datetime
import os
import struct
import sys
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox import devicesql
from modulr.rekordbox.usb import PLAYLIST_ENTRIES, PLAYLIST_TREE, TRACKS, data_pages, parse, slots

PAGE = 4096
TABLES = 20
INDEX_FLAGS = 0x64


def blank():
    """An export.pdb as a new drive has it: every table an index page and a spare page past the end."""
    heads, pages = [], []
    for table in range(TABLES):
        index, spare = table + 1, TABLES + 1 + table
        heads.append(struct.pack("<4I", table, spare, index, index))
        body = bytearray(PAGE)
        struct.pack_into("<3I", body, 4, index, table, spare)
        body[0x1B] = INDEX_FLAGS
        pages.append(bytes(body))
    header = struct.pack("<7I", 0, PAGE, TABLES, 2 * TABLES + 1, 1, 10, 0) + b"".join(heads)
    return header.ljust(PAGE, b"\0") + b"".join(pages)


def content(ident, title, path, artist=1, album=1):
    return NS(content_id=ident, title=title, path=path, fileName=os.path.basename(path), isrc="", djComment="",
              analysisDataFilePath=f"/PIONEER/USBANLZ/P001/{ident:08X}/ANLZ0000.DAT", bpmx100=12850, key_id=3,
              dateAdded=datetime.datetime(2026, 12, 31), releaseDate=None, isKuvoDeliverStatusOn=1,
              isHotCueAutoLoadOn=1, artist_id_artist=artist, album_id=album, genre_id=1, image_id=7,
              samplingRate=44100, fileSize=1000, bitrate=320, bitDepth=16, length=200, fileType=1,
              masterContentId=5, masterDbId=6, contentLink=0xD0700, analysedBits=41)


def node(ident, name, tracks=(), parent=0, order=0, folder=False):
    return {"id": ident, "parent": parent, "order": order, "folder": folder, "name": name, "tracks": list(tracks)}


def library(contents, nodes):
    return {"contents": contents, "nodes": nodes, "genres": {1: "Techno"}, "labels": {}, "keys": {3: "Fm"},
            "images": {7: "/PIONEER/Artwork/00001/a7.jpg"}, "artists": {1: "Burial", 2: "Jóhann Jóhannsson"},
            "albums": {1: (1, "Untrue"), 2: (2, "Orphée " * 30)}}


def tree(nodes):
    return sorted((n["id"], n["parent"], n["order"], n["folder"], n["name"], tuple(n["tracks"])) for n in nodes)


class MirrorTests(unittest.TestCase):
    def setUp(self):
        self.contents = [content(1, "Archangel", "/Contents/Burial/Untrue/archangel.mp3"),
                         content(2, "Flight from the City é", "/Contents/Jóhann/Orphée/flight.mp3", 2, 2)]
        self.nodes = [node(4, "Sets", folder=True, order=1), node(6, "Warm Up", [2, 1], parent=4, order=1),
                      node(5, "Later", [1], order=2), node(8, "Empty", order=3)]

    def mirrored(self, data, contents=None, nodes=None):
        return devicesql.mirror(data, library(self.contents if contents is None else contents,
                                        self.nodes if nodes is None else nodes))

    def test_track_header_is_the_size_rekordbox_writes(self):
        self.assertEqual(devicesql.TRACK_HEAD.size, 0x5E)

    def test_an_empty_file_takes_the_whole_library(self):
        out, stats = self.mirrored(blank())
        tracks, nodes = parse(out)
        self.assertEqual(stats["tracks"], 2)
        self.assertEqual(tracks[2], {"path": "/Contents/Jóhann/Orphée/flight.mp3", "bpm": 128.5, "key": "Fm",
                                     "anlz": "/PIONEER/USBANLZ/P001/00000002/ANLZ0000.DAT"})
        self.assertEqual(tree(nodes), tree(self.nodes))

    def test_a_second_run_changes_nothing(self):
        out, _ = self.mirrored(blank())
        again, stats = self.mirrored(out)
        self.assertEqual((again, stats), (out, {"tracks": 0, "removed": 0}))

    def test_removed_renamed_and_reordered_playlists_follow(self):
        out, _ = self.mirrored(blank())
        nodes = [node(4, "Sets", folder=True, order=2), node(6, "Warm Up 2", [1, 2], order=1),
                 node(9, "New", [2], parent=4, order=1)]
        changed, stats = self.mirrored(out, nodes=nodes)
        self.assertEqual(tree(parse(changed)[1]), tree(nodes))
        self.assertEqual(stats["removed"], 3)
        start = next(data_pages(changed, PLAYLIST_TREE))
        self.assertEqual(changed[start + 0x1B] & devicesql.HAS_ABSENT_ROWS, devicesql.HAS_ABSENT_ROWS)

    def test_every_touched_page_records_its_edit(self):
        out, _ = self.mirrored(blank())
        sequence = struct.unpack_from("<I", out, devicesql.SEQUENCE_AT)[0]
        for table in (TRACKS, PLAYLIST_TREE, PLAYLIST_ENTRIES):
            for start in data_pages(out, table):
                touched = sum(struct.unpack_from("<H", out, base - 2)[0].bit_count()
                              for slot, base, bit in slots(out, start) if bit == 0)
                self.assertEqual(struct.unpack_from("<H", out, start + devicesql.TOUCHED_COUNT_AT)[0], touched)
                self.assertLess(struct.unpack_from("<I", out, start + devicesql.PAGE_SEQUENCE_AT)[0], sequence)

    def test_a_long_playlist_spills_onto_new_pages(self):
        contents = [content(i, f"Track {i}", f"/Contents/a/b/{i}.mp3") for i in range(1, 41)]
        nodes = [node(n, f"List {n}", range(1, 41), order=n) for n in range(1, 21)]
        out, _ = self.mirrored(blank(), contents, nodes)
        tracks, found = parse(out)
        self.assertEqual((len(tracks), tree(found)), (40, tree(nodes)))
        self.assertGreater(len(list(data_pages(out, PLAYLIST_ENTRIES))), 1)
        self.assertEqual(len(out) % PAGE, 0)

    def test_a_spare_page_in_use_is_refused(self):
        data = bytearray(blank() + bytes(PAGE * TABLES))
        data[(TABLES + 1) * PAGE + 0x1B] = devicesql.DATA_PAGE
        with self.assertRaises(devicesql.NoRoom):
            self.mirrored(bytes(data))


if __name__ == "__main__":
    unittest.main()
