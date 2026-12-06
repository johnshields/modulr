"""End-to-end pipelines orchestrating analysers + tag IO + filename ops.
Each pipeline class owns one CLI-facing operation:
  AnalysePipeline        -- detect BPM/key, write tags, optional rename
  ResetPipeline          -- rename to the chosen format without key and BPM
  SyncFilenamePipeline   -- rename to the chosen format using existing tags
  ConvertPipeline        -- transcode wav/m4a to 320 kbps MP3 via ffmpeg
  BrightenPipeline       -- ffmpeg exciter + high-shelf for dull / lossy tracks
"""
import os

from .analysis.analyser import TrackAnalyser, default_analyser
from .logger import log, log_batch, log_done, log_error, log_progress
from .mastering import align
from .mastering.ffmpeg import FfmpegRunner, err_excerpt
from .metadata import naming
from .metadata.files import list_audio
from .metadata.tags import TagIO
from .rekordbox import reader as rekordbox_reader

_TAG_EXTS = (".mp3", ".m4a", ".wav", ".mp4", ".aac", ".aif", ".aiff")

# Every non-mp3 source ffmpeg can transcode to mp3. Broader than _TAG_EXTS,
# which is limited to formats the tag backends read/write.
_CONVERT_SRC_EXTS = (".flac", ".wav", ".m4a", ".mp4", ".aac", ".aif",
                     ".aiff", ".ogg", ".opus", ".wma", ".alac")


class _BasePipeline:
    """Shared dependency wiring + folder iteration plumbing."""

    def __init__(self, tag_io: TagIO | None = None):
        self.tag_io = tag_io or TagIO()

    def _iterate_folder(self, folder, handler, **kwargs):
        log_batch(list_audio(folder, exts=_TAG_EXTS), handler, **kwargs)

    def _rename_or_sync_title(self, path, name, new_name):
        """Rename to new_name, or only sync the title when the name is unchanged.
        A clashing target is skipped rather than disambiguated.
        """
        new_path = os.path.join(os.path.dirname(path), new_name)
        if new_path == path:
            self.tag_io.sync_title_to_filename(path)
            log(f"OK: {name} (synced title)")
            return
        if os.path.exists(new_path):
            log(f"SKIP: {name} -> {new_name} (collision)")
            return
        if self.tag_io.rename_and_sync_title(path, new_path):
            log(f"RENAMED: {name} -> {new_name}")


class AnalysePipeline(_BasePipeline):
    """Detect BPM + key, write tags, optionally rename to DJ format.
    Already-tagged tracks short-circuit detection but still rename on demand.
    """

    def __init__(self, analyser: TrackAnalyser | None = None,
                 tag_io: TagIO | None = None, rekordbox=None):
        super().__init__(tag_io)
        self.analyser = analyser or default_analyser()
        # rekordbox's own results, read once per run when it is the chosen source.
        self._rekordbox = rekordbox

    def _from_rekordbox(self, path):
        if not rekordbox_reader.preferred():
            return None
        if self._rekordbox is None:
            self._rekordbox = rekordbox_reader.analysis()
        hit = self._rekordbox.get(rekordbox_reader.fold(path))
        return hit[1:] if hit else None

    def run_one(self, path, do_rename, idx=None, total=None,
                allow_skip=True):
        filename = os.path.basename(path)
        if idx is not None:
            log_progress(idx, total, filename)

        musical, bpm = self._resolve(path, filename, allow_skip)
        if musical is None:
            return
        if do_rename:
            self._rename_to_dj(path, filename, musical, bpm)

    def run_folder(self, folder, do_rename, only_untagged=False):
        """Iterate over folder. When `only_untagged` is set, pre-filter the
        list so progress reflects the un-analysed subset only, instead of
        marching past every track and printing SKIP for the tagged ones.
        """
        files = list_audio(folder, exts=_TAG_EXTS)
        if only_untagged:
            files = [p for p in files if not self.tag_io.has_pair(p)]
        log_batch(files, self.run_one,
                  do_rename=do_rename, allow_skip=not only_untagged)

    def _resolve(self, path, filename, allow_skip):
        """Return (musical, bpm) — either from tags (skip) or fresh detection."""
        if allow_skip and self.tag_io.has_pair(path):
            existing_key, existing_bpm = self.tag_io.read_pair(path)
            if existing_key and existing_bpm:
                self.tag_io.rewrite_normalised_key(path, existing_key)
                log(f"SKIP: {filename} (already tagged) "
                    f"key={existing_key} bpm={existing_bpm}")
                return existing_key, existing_bpm
            log(f"SKIP: {filename} (already tagged)")
            return None, None

        if hit := self._from_rekordbox(path):
            musical, bpm = hit
            log(f"RESULT: {filename} key={musical} bpm={bpm} (rekordbox)")
            self.tag_io.write_pair(path, bpm, musical)
            return musical, bpm
        try:
            _, musical, bpm = self.analyser.analyse(path)
        except Exception as e:
            log_error(f"{filename}: {e}")
            return None, None
        log(f"RESULT: {filename} key={musical} bpm={bpm}")
        self.tag_io.write_pair(path, bpm, musical)
        return musical, bpm

    def _rename_to_dj(self, path, filename, musical, bpm):
        directory = os.path.dirname(path)
        # Resolve the artist credit before the move.
        artist = self.tag_io.derived_artist(path, filename)
        new_name = self.tag_io.derived_name(path, filename, musical, bpm)
        new_path = os.path.join(directory, new_name)
        if new_path == path:
            self.tag_io.sync_title_to_filename(path)
            self._apply_artist(path, artist)
            return
        # Number a clashing target, keeping the key/BPM block last.
        n = 2
        while os.path.exists(new_path) and os.path.normcase(new_path) != os.path.normcase(path):
            new_name = self.tag_io.derived_name(path, filename, musical, bpm, copy=n)
            new_path = os.path.join(directory, new_name)
            n += 1
        if self.tag_io.rename_and_sync_title(path, new_path):
            log(f"RENAMED: {filename} -> {new_name}")
            self._apply_artist(new_path, artist)

    def _apply_artist(self, path, artist):
        """Write the ARTIST tag only when it changes."""
        if not artist:
            return
        if (self.tag_io.read_artist(path) or "").strip() == artist:
            return
        self.tag_io.set_tag(path, "artist", artist)


class AdoptRekordboxPipeline(_BasePipeline):
    """Takes rekordbox's BPM and key for every file whose tags disagree, once
    rekordbox has analysed it. Tags are rewritten; a file whose name already
    carries a key/BPM block is renamed to match (its MOVED line lets Modulr
    relocate it in rekordbox, so cues stay attached). Other names are left."""

    def run(self, table=None):
        table = rekordbox_reader.analysis() if table is None else table
        changed = 0
        for path, key, bpm in table.values():
            if not path.lower().endswith(_TAG_EXTS) or not os.path.exists(path):
                continue
            have_key, have_bpm = self.tag_io.read_pair(path)
            if (have_key, have_bpm) == (key, bpm):
                continue
            name = os.path.basename(path)
            self.tag_io.write_pair(path, bpm, key)
            log(f"ADOPTED: {name} key={key} bpm={bpm} (was {have_key} {have_bpm})")
            changed += 1
            if naming.strip_decorations(os.path.splitext(name)[0]) == os.path.splitext(name)[0]:
                continue
            new_name = self.tag_io.derived_dj_name(path, key, bpm, keep_numbers=True)
            new_path = os.path.join(os.path.dirname(path), new_name)
            if new_name != name and not os.path.exists(new_path):
                if self.tag_io.rename_and_sync_title(path, new_path):
                    log(f"RENAMED: {name} -> {new_name}")
        log(f"ADOPT_DONE: {changed}")


class ResetPipeline(_BasePipeline):
    """Rename to the chosen format without its key/BPM block (naming.py)."""

    def run_one(self, path, idx=None, total=None):
        filename = os.path.basename(path)
        if idx is not None:
            log_progress(idx, total, filename)

        new_name = self.tag_io.derived_name(path, filename)
        if not os.path.splitext(new_name)[0]:
            log(f"SKIP: {filename} (empty stem)")
            return
        self._rename_or_sync_title(path, filename, new_name)

    def run_folder(self, folder):
        self._iterate_folder(folder, self.run_one)


class SyncFilenamePipeline(_BasePipeline):
    """Rename to the chosen format using existing TKEY/TBPM tags (naming.py)."""

    def run(self, folder):
        self._iterate_folder(folder, self._sync_one)

    def _sync_one(self, path, idx, total):
        name = os.path.basename(path)
        log_progress(idx, total, name)
        key, bpm = self.tag_io.read_pair(path)
        if not key or not bpm:
            log(f"SKIP: {name} (missing tags)")
            return
        # The default format leaves any name already ending in _KEY_BPM alone, as before.
        if naming.settings().is_slug and os.path.splitext(name)[0].lower().endswith(f"_{key}_{bpm}".lower()):
            log(f"OK: {name} (already has suffix)")
            return
        new_name = self.tag_io.derived_dj_name(path, key, bpm, keep_numbers=True)
        if new_name == name:
            log(f"OK: {name} (already named)")
            return
        self._rename_or_sync_title(path, name, new_name)


class ConvertPipeline(_BasePipeline):
    """Transcode wav/m4a to 320 kbps CBR MP3, preserving metadata.
    Output sits next to the source with the same stem; original is left intact
    so Swift can move it to Trash atomically after the convert succeeds.
    """

    BITRATE = "320k"

    def __init__(self, ffmpeg: FfmpegRunner | None = None,
                 tag_io: TagIO | None = None):
        super().__init__(tag_io)
        self._ffmpeg = ffmpeg or FfmpegRunner()

    def convert_folder(self, folder, delete_original=False):
        """Transcode every non-mp3 file in folder. Skips mp3s and existing targets."""
        files = list_audio(folder, exts=_CONVERT_SRC_EXTS)
        log(f"TOTAL: {len(files)}")
        if not files:
            log_done(); return
        if not self._ffmpeg.available():
            return

        for i, src in enumerate(files, 1):
            name = os.path.basename(src)
            log_progress(i, len(files), name)
            self._convert_one(src, log_label=name, delete_original=delete_original)
        log_done()

    def convert_to_mp3(self, src_path):
        name = os.path.basename(src_path)
        log_progress(1, 1, name)
        if not self._ffmpeg.available():
            return
        self._convert_one(src_path, log_label=name, delete_original=False)
        log_done()

    def _convert_one(self, src_path, log_label, delete_original):
        stem, ext = os.path.splitext(src_path)
        if ext.lower() == ".mp3":
            log_error(f"{log_label} is already mp3"); return
        dst = f"{stem}.mp3"
        if os.path.exists(dst):
            log_error(f"{os.path.basename(dst)} already exists"); return

        log(f"CONVERTING: {log_label} -> {os.path.basename(dst)} @ {self.BITRATE}")
        # -cutoff 22050 disables LAME's default ~19 kHz lowpass so the MP3
        # keeps the source's full top-end (matters for WAV/m4a -> MP3 fidelity
        # scoring). Skipping -compression_level since ffmpeg's wrapper inverts
        # LAME's quality scale and the default (5) is already good.
        # -write_xing 0 drops the gapless header: rekordbox ignores it and
        # hears its frame as extra silence, so without it every player hears
        # the same fixed offset, which align.measure() can then report.
        ok, err = self._ffmpeg.transcode(
            src_path, dst,
            codec="libmp3lame", bitrate=self.BITRATE,
            extra_args=["-cutoff", "22050", "-write_xing", "0"],
        )
        if not ok:
            log_error(f"ffmpeg: {err_excerpt(err)}")
            return
        # Carry tags + artwork — ffmpeg -map_metadata 0 is unreliable for APIC
        # across format boundaries (esp. wav/m4a -> mp3).
        self.tag_io.carry_metadata(src_path, dst)
        log(f"CONVERTED: {os.path.basename(dst)}")
        # Full paths and the measured offset, so rekordbox cues can follow the
        # MP3 once the original goes. No offset means it is not the same audio.
        ffmpeg = self._ffmpeg.binary()
        offset = align.measure(src_path, dst, ffmpeg, os.path.join(os.path.dirname(ffmpeg), "ffprobe"))
        src_full, dst_full = os.path.abspath(src_path), os.path.abspath(dst)
        log(f"ALIGNED: {src_full}\t{dst_full}\t{'' if offset is None else offset}")
        if delete_original:
            try:
                os.unlink(src_path)
                log(f"REMOVED_SOURCE: {log_label}")
                log(f"REPLACED: {src_full}\t{dst_full}")
            except Exception as e:
                log_error(f"could not remove source: {e}")


class BrightenPipeline(_BasePipeline):
    """ffmpeg exciter + treble shelf for dull / lossy tracks.
    Writes a `_bright` sibling next to the source so the caller can A/B before
    committing. Bitrate matches the source (mp3 / m4a) or PCM for wav.
    """

    BITRATE = "320k"
    EXCITER = "aexciter=amount=2.5:drive=3:blend=0:freq=7500:ceil=11000:listen=disabled"
    SHELF = "treble=g=3.5:f=10000:width_type=q:width=0.7"
    LIMITER = "alimiter=limit=0.97"

    def __init__(self, ffmpeg: FfmpegRunner | None = None,
                 tag_io: TagIO | None = None):
        super().__init__(tag_io)
        self._ffmpeg = ffmpeg or FfmpegRunner()

    def brighten(self, src_path):
        name = os.path.basename(src_path)
        log_progress(1, 1, name)
        if not self._ffmpeg.available():
            return

        stem, ext = os.path.splitext(src_path)
        dst = f"{stem}_bright{ext}"
        if os.path.exists(dst):
            log_error(f"{os.path.basename(dst)} already exists"); log_done(); return

        codec = self._ffmpeg.codec_for(src_path)
        filters = ",".join([self.EXCITER, self.SHELF, self.LIMITER])
        bitrate = None if codec == "pcm_s16le" else self.BITRATE

        log(f"BRIGHTENING: {name} -> {os.path.basename(dst)}")
        ok, err = self._ffmpeg.transcode(
            src_path, dst, filters=filters, codec=codec, bitrate=bitrate,
        )
        if not ok:
            log_error(f"ffmpeg: {err_excerpt(err)}")
            log_done(); return
        self.tag_io.carry_metadata(src_path, dst)
        log(f"BRIGHTENED: {os.path.basename(dst)}")
        log_done()
