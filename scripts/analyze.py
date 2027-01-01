#!/usr/bin/env python3
"""Modulr analyze + tag CLI.
Thin dispatcher over the modulr package. Maintains the stdout protocol
consumed by Modulr/Audio/Analysis/PythonRunner.swift (PROGRESS / DONE / ERROR lines).
"""
import argparse
import os
import sys
import warnings

warnings.filterwarnings("ignore")

# Allow `python scripts/analyze.py ...` from project root regardless of cwd.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from modulr.logger import log_batch, log_error
from modulr.mastering.loudness import LoudnessNormalizer
from modulr.mastering.silence import SilenceTrimmer
from modulr.metadata.tags import TagIO
from modulr.pipelines import (
    AdoptRekordboxPipeline,
    AnalyzePipeline,
    BrightenPipeline,
    ConvertPipeline,
    ResetPipeline,
    SyncFilenamePipeline,
)


def _build_parser():
    p = argparse.ArgumentParser()
    p.add_argument("--folder")
    p.add_argument("--file")
    p.add_argument("--prepare-files", nargs="+", metavar="FILE",
                   help="Analyze untagged, keep tagged, then rename each to DJ format")
    p.add_argument("--reanalyze-files", nargs="+", metavar="FILE",
                   help="Force fresh BPM+key detection ignoring existing tags, then rename")
    p.add_argument("--rename", action="store_true")
    p.add_argument("--only-untagged", action="store_true",
                   help="With --folder, skip tracks that already have BPM and key")
    p.add_argument("--reset", action="store_true",
                   help="Strip _KEY_BPM and NNN_ from filenames; do not analyze")
    p.add_argument("--normalize", metavar="FOLDER",
                   help="Measure loudness of all tracks; report gain plan")
    p.add_argument("--normalize-file", metavar="FILE",
                   help="Boost one track to safe peak (-0.3 dBFS)")
    p.add_argument("--apply", action="store_true",
                   help="With --normalize/--normalize-file, re-encode to apply gain")
    p.add_argument("--sync-filename", metavar="FOLDER",
                   help="Append _KEY_BPM to filenames using existing tags")
    p.add_argument("--set-title", nargs=2, metavar=("PATH", "TITLE"))
    p.add_argument("--set-tag", nargs=3, metavar=("PATH", "FRAME", "VALUE"))
    p.add_argument("--set-artwork", nargs=3, metavar=("PATH", "IMAGE", "MIME"))
    p.add_argument("--remove-artwork", metavar="PATH")
    p.add_argument("--convert-mp3", metavar="FILE",
                   help="Transcode wav/m4a to 320 kbps CBR MP3 next to source")
    p.add_argument("--convert-folder-mp3", metavar="FOLDER",
                   help="Bulk transcode every non-mp3 audio file in FOLDER to 320 kbps MP3")
    p.add_argument("--delete-source", action="store_true",
                   help="With --convert-folder-mp3, delete each original after successful encode")
    p.add_argument("--brighten", metavar="FILE",
                   help="Run ffmpeg exciter + high-shelf on FILE; writes a _bright sibling")
    p.add_argument("--trim-silence", metavar="FILE",
                   help="Trim trailing silence over 10s from FILE")
    p.add_argument("--boost-file-sibling", metavar="FILE",
                   help="Measure peak + write a _loud sibling lifted to ~ -0.3 dBFS")
    p.add_argument("--rekordbox-sync", metavar="REQUEST",
                   help="Two-way sync the playlists in the JSON file REQUEST with rekordbox")
    p.add_argument("--rekordbox-adopt", action="store_true",
                   help="Take rekordbox's BPM and key for files whose tags disagree")
    p.add_argument("--rekordbox-tracks", action="store_true",
                   help="Print the files in the rekordbox collection as JSON (read-only)")
    p.add_argument("--playlist-name", action="store_true",
                   help="Print a generated adjective-noun name for a new playlist")
    p.add_argument("--rekordbox-playlists", action="store_true",
                   help="Print rekordbox's playlists and their files as JSON (read-only)")
    p.add_argument("--rekordbox-usb", metavar="DRIVE",
                   help="Print the playlists, cues and beat grids of the rekordbox export on DRIVE as JSON (read-only)")
    p.add_argument("--rekordbox-settings", metavar="REQUEST",
                   help="Read USB My Settings or apply a confirmed profile to rekordbox")
    p.add_argument("--rekordbox-export", metavar="REQUEST",
                   help="Export the playlists in the JSON file REQUEST onto a rekordbox USB drive")
    return p


def _require_target(args, missing):
    """Exits with an error unless --file or --folder is given."""
    if not args.file and not args.folder:
        log_error(missing)
        sys.exit(1)


def _analyze(args):
    pipeline = AnalyzePipeline()
    if args.file:
        pipeline.run_one(args.file, args.rename, allow_skip=False)
        return
    _require_target(args, "need --folder or --file")
    pipeline.run_folder(args.folder, args.rename, only_untagged=args.only_untagged)


def _reset(args):
    pipeline = ResetPipeline()
    if args.file:
        pipeline.run_one(args.file)
        return
    _require_target(args, "--reset needs --folder or --file")
    pipeline.run_folder(args.folder)


def _analyze_files(files, allow_skip):
    pipeline = AnalyzePipeline()
    log_batch(files, pipeline.run_one, do_rename=True, allow_skip=allow_skip)


def _rekordbox_sync(args):
    from modulr.rekordbox.writer import sync_from_file
    sync_from_file(args.rekordbox_sync)


def _rekordbox_tracks(args):
    from modulr.rekordbox.reader import print_tracks
    print_tracks()


def _playlist_name(args):
    from modulr.kurlname import print_playlist_name
    print_playlist_name()


def _rekordbox_playlists(args):
    from modulr.rekordbox.reader import print_playlists
    print_playlists()


def _rekordbox_usb(args):
    from modulr.rekordbox.usb import print_drive
    print_drive(args.rekordbox_usb)


def _rekordbox_settings(args):
    from modulr.rekordbox.my_settings import settings_from_file
    settings_from_file(args.rekordbox_settings)


def _rekordbox_export(args):
    from modulr.rekordbox.export import export_from_file
    export_from_file(args.rekordbox_export)


# Flag and action, checked in order: the first flag given runs, else analyze.
ACTIONS = (
    ("rekordbox_sync", _rekordbox_sync),
    ("rekordbox_adopt", lambda a: AdoptRekordboxPipeline().run()),
    ("rekordbox_tracks", _rekordbox_tracks),
    ("rekordbox_playlists", _rekordbox_playlists),
    ("rekordbox_usb", _rekordbox_usb),
    ("rekordbox_settings", _rekordbox_settings),
    ("rekordbox_export", _rekordbox_export),
    ("playlist_name", _playlist_name),
    # --prepare-files keeps existing tags; --reanalyze-files forces detection.
    ("prepare_files", lambda a: _analyze_files(a.prepare_files, allow_skip=True)),
    ("reanalyze_files", lambda a: _analyze_files(a.reanalyze_files, allow_skip=False)),
    ("normalize", lambda a: LoudnessNormalizer().match_folder(a.normalize, apply=a.apply)),
    ("normalize_file", lambda a: LoudnessNormalizer().boost_one(a.normalize_file, apply=a.apply)),
    ("sync_filename", lambda a: SyncFilenamePipeline().run(a.sync_filename)),
    ("set_title", lambda a: TagIO().set_title(*a.set_title)),
    ("set_tag", lambda a: TagIO().set_tag(*a.set_tag)),
    ("set_artwork", lambda a: TagIO().set_artwork(*a.set_artwork)),
    ("remove_artwork", lambda a: TagIO().remove_artwork(a.remove_artwork)),
    ("convert_mp3", lambda a: ConvertPipeline().convert_to_mp3(a.convert_mp3)),
    ("convert_folder_mp3", lambda a: ConvertPipeline().convert_folder(
        a.convert_folder_mp3, delete_original=a.delete_source)),
    ("brighten", lambda a: BrightenPipeline().brighten(a.brighten)),
    ("boost_file_sibling", lambda a: LoudnessNormalizer().boost_to_sibling(a.boost_file_sibling)),
    ("trim_silence", lambda a: SilenceTrimmer().trim_one(a.trim_silence)),
    ("reset", _reset),
)


def main():
    args = _build_parser().parse_args()
    run = next((action for flag, action in ACTIONS if getattr(args, flag)), _analyze)
    run(args)


if __name__ == "__main__":
    main()
