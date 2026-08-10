# Modulr

Open-source DJ companion for macOS, built with Swift and SwiftUI, that detects BPM and key, tags and renames tracks in DJ format, and manages playlists and favourites.
Audio analysis runs through a Python toolkit invoked as a subprocess; playlists, favourites and recents are persisted to a local SQLite database.

![Modulr](assets/img/modulr.png)

## Components

- **Modulr.app**: entry point to the system. SwiftUI interface for browsing folders, playlists and favourites, tagging tracks, playback with waveform/spectrogram, and triggering analysis. Talks to the Python toolkit as a subprocess and to SQLite for persistence.
- **scripts/analyze.py + scripts/modulr**: Python analysis toolkit invoked by the app per track. Runs Essentia (edmm key profile) and madmom (CNN/RNN), with librosa as fallback, to detect BPM and key, and ffmpeg `volumedetect` to measure loudness.
- **TagEditor / TagService**: reads and writes ID3/MP4 tags, renames files into `title_KEY_BPM` format, and finds artwork via the iTunes API.
- **PlaylistStore / RecentsStore**: SQLite persistence for playlists, favourites and recents.

All app-to-toolkit communication runs through subprocess calls to `analyze.py`.

## Storage

Local SQLite database, no server, no network calls beyond the iTunes artwork lookup:

- `playlists` + `playlist_tracks`: ordered track URLs per playlist, soft-deleted via `deleted_at`
- Recents and favourite folders/tracks persisted the same way
- Tags and renames are written directly to the audio files themselves, not just the database

## Running the Project

### Stack

- Swift + SwiftUI, AVFoundation, Accelerate
- Python (essentia, madmom, librosa, ffmpeg, mutagen)
- macOS 14 (Sonoma) or later, Xcode command line tools, Homebrew

### 1. Set up dependencies

```bash
git clone https://github.com/johnshields/modulr.git
cd modulr
bash scripts/setup.sh
```

One-time brew + pip dependencies.

### 2. Build and install

```bash
bash scripts/run.sh --install
```

Builds a release binary, wraps it as `Modulr.app`, installs to `/Applications` and launches it.

### 3. Package a release

```bash
bash scripts/package.sh
```

Builds `dist/Modulr-<version>.dmg` and prints its `sha256` for `Casks/modulr.rb`. Set `DEVELOPER_ID` and `NOTARY_PROFILE` to sign and notarise.

### Homebrew

```bash
brew install --cask fromlost/modulr/modulr
```

## User guide

See [assets/user-guide.md](assets/user-guide.md) for a walkthrough with screenshots.

## Features

- BPM + key detection (Essentia edmm key profile and madmom CNN/RNN, with librosa fallback)
- Camelot-compatible key highlighting on the active track
- Search by title, key or BPM
- Tag editor with iTunes artwork finder
- Loudness measure and match (ffmpeg volumedetect)
- Tempo + pitch bake (`asetrate` + `atempo`)
- DJ-format rename `title_KEY_BPM` with edit-order drag reorder
- Bulk move, add and re-analyse tracks via sortable track-picker sheets
- Playlists, favourites and recents in a local SQLite database
- Rekordbox-style RGB waveform (low/mid/high mapped to red/green/blue)
- Spectrogram with frequency-energy colourmap and cutoff quality verdict
- Stereo meters, hover-scrub timer
- Follows the macOS system accent colour
- Folders sort newest-added first; playlists by track number
- Open With integration (single-instance window)

## License

[MIT](LICENSE)
