#!/usr/bin/env python3
"""Modulr analyse + tag CLI.
Thin dispatcher over the modulr package. Maintains the stdout protocol
consumed by Audio/PythonRunner.swift (PROGRESS / DONE / ERROR lines).
"""
import argparse
import os
import sys
import warnings

warnings.filterwarnings("ignore")

# Allow `python scripts/analyze.py ...` from project root regardless of cwd.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from modulr.logger import log_batch, log_error
from modulr.mastering.loudness import LoudnessNormaliser
from modulr.mastering.silence import SilenceTrimmer
from modulr.mastering.tweak import TempoPitchBaker
from modulr.metadata.tags import TagIO
from modulr.pipelines import (
    AdoptRekordboxPipeline,
    AnalysePipeline,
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
                   help="Analyse untagged, keep tagged, then rename each to DJ format")
    p.add_argument("--reanalyse-files", nargs="+", metavar="FILE",
                   help="Force fresh BPM+key detection ignoring existing tags, then rename")
    p.add_argument("--rename", action="store_true")
    p.add_argument("--only-untagged", action="store_true",
                   help="With --folder, skip tracks that already have BPM and key")
    p.add_argument("--reset", action="store_true",
                   help="Strip _KEY_BPM and NNN_ from filenames; do not analyse")
    p.add_argument("--normalize", metavar="FOLDER",
                   help="Measure loudness of all tracks; report gain plan")
    p.add_argument("--normalize-file", metavar="FILE",
                   help="Boost one track to safe peak (-0.3 dBFS)")
    p.add_argument("--apply", action="store_true",
                   help="With --normalize/--normalize-file, re-encode to apply gain")
    p.add_argument("--sync-filename", metavar="FOLDER",
                   help="Append _KEY_BPM to filenames using existing tags")
    p.add_argument("--bake-tweak", nargs=5,
                   metavar=("PATH", "RATE", "CENTS", "BPM", "KEY"),
                   help="Bake tempo+pitch into a track. Use - for missing BPM/KEY.")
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
    p.add_argument("--trim-silence-folder", metavar="FOLDER",
                   help="Trim trailing silence over 10s from every track in FOLDER")
    p.add_argument("--boost-file-sibling", metavar="FILE",
                   help="Measure peak + write a _loud sibling lifted to ~ -0.3 dBFS")
    p.add_argument("--rekordbox-sync", metavar="REQUEST",
                   help="Two-way sync the playlists in the JSON file REQUEST with rekordbox")
    p.add_argument("--rekordbox-adopt", action="store_true",
                   help="Take rekordbox's BPM and key for files whose tags disagree")
    p.add_argument("--rekordbox-tracks", action="store_true",
                   help="Print the files in the rekordbox collection as JSON (read-only)")
    return p


def _require_target(args, missing):
    """Exits with an error unless --file or --folder is given."""
    if not args.file and not args.folder:
        log_error(missing)
        sys.exit(1)


def _analyse(args):
    pipeline = AnalysePipeline()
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


def _analyse_files(files, allow_skip):
    pipeline = AnalysePipeline()
    log_batch(files, pipeline.run_one, do_rename=True, allow_skip=allow_skip)


def _number(text, default):
    try:
        return float(text)
    except (ValueError, TypeError):
        return default


def _given(text):
    """None for a value passed as "-" (not known)."""
    return text if text and text != "-" else None


def _bake(args):
    path, rate, cents, bpm, key = args.bake_tweak
    TempoPitchBaker().bake(path, _number(rate, 1.0), _number(cents, 0.0),
                           new_bpm=int(bpm) if _given(bpm) else None, new_key=_given(key))


def _rekordbox_sync(args):
    from modulr.rekordbox.writer import sync_from_file
    sync_from_file(args.rekordbox_sync)


def _rekordbox_tracks(args):
    from modulr.rekordbox.reader import print_tracks
    print_tracks()


# Flag and action, checked in order: the first flag given runs, else analyse.
ACTIONS = (
    ("rekordbox_sync", _rekordbox_sync),
    ("rekordbox_adopt", lambda a: AdoptRekordboxPipeline().run()),
    ("rekordbox_tracks", _rekordbox_tracks),
    # --prepare-files keeps existing tags; --reanalyse-files forces detection.
    ("prepare_files", lambda a: _analyse_files(a.prepare_files, allow_skip=True)),
    ("reanalyse_files", lambda a: _analyse_files(a.reanalyse_files, allow_skip=False)),
    ("normalize", lambda a: LoudnessNormaliser().match_folder(a.normalize, apply=a.apply)),
    ("normalize_file", lambda a: LoudnessNormaliser().boost_one(a.normalize_file, apply=a.apply)),
    ("sync_filename", lambda a: SyncFilenamePipeline().run(a.sync_filename)),
    ("bake_tweak", _bake),
    ("set_title", lambda a: TagIO().set_title(*a.set_title)),
    ("set_tag", lambda a: TagIO().set_tag(*a.set_tag)),
    ("set_artwork", lambda a: TagIO().set_artwork(*a.set_artwork)),
    ("remove_artwork", lambda a: TagIO().remove_artwork(a.remove_artwork)),
    ("convert_mp3", lambda a: ConvertPipeline().convert_to_mp3(a.convert_mp3)),
    ("convert_folder_mp3", lambda a: ConvertPipeline().convert_folder(
        a.convert_folder_mp3, delete_original=a.delete_source)),
    ("brighten", lambda a: BrightenPipeline().brighten(a.brighten)),
    ("boost_file_sibling", lambda a: LoudnessNormaliser().boost_to_sibling(a.boost_file_sibling)),
    ("trim_silence", lambda a: SilenceTrimmer().trim_one(a.trim_silence)),
    ("trim_silence_folder", lambda a: SilenceTrimmer().trim_folder(a.trim_silence_folder)),
    ("reset", _reset),
)


def main():
    args = _build_parser().parse_args()
    run = next((action for flag, action in ACTIONS if getattr(args, flag)), _analyse)
    run(args)


if __name__ == "__main__":
    main()
