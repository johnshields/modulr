# Modulr

Less admin, more mixing. An open-source DJ toolkit for Mac to tidy your library, check audio quality and record your sets.

Modulr is built with Swift and SwiftUI.
Audio analysis runs through a Python toolkit invoked as a subprocess; playlists, favorites and recents are persisted to a local SQLite database.

![Modulr playing The Shape of Things to Come from glossy_rototom with Echo and recording active](assets/img/modulr_v1.0.26.png)

Latest release: [Modulr 1.0.27](https://github.com/johnshields/modulr/releases/tag/v1.0.27)

## Features

### Library and tagging

- BPM and key detection, from Modulr's analyzer or from rekordbox first with decimals
- Camelot-compatible key highlighting, search by title, key or BPM
- Tag editor with iTunes artwork finder
- DJ filenames default to `title (remix) [KEY, BPM]`. Change the format, case, key notation and brackets in **Settings > Analysis**
- Genres filled from iTunes, set by hand or in bulk
- Loudness measure and match, tempo + pitch bake
- Bulk move, add and re-analyze tracks
- Playlists, favorites and recents in a local SQLite database
- Copy selected tracks in display order, then paste them into a local playlist without duplicating entries
- Undo and redo playlist, folder, cue and beat grid edits with ⌘Z and ⇧⌘Z
- Find duplicate tracks in a crate, with bitrate and quality side by side
- Spectrogram with cutoff quality verdict
- Open With integration (single-instance window)

### Decks and mixer

- rekordbox-style RGB waveform
- Pioneer DDJ-FLX4 or DDJ-800 as two CDJ-style decks
- Software mixer for both decks, with headphone cue and master recording in WAV, AIFF, FLAC, M4A or MP3
- Mixer view: both decks side by side over stacked beat-matching waveforms and a phase meter
- Deck screens on an external display

### Cues

- Hot cues, memory cues and a saved CUE point set in Modulr: keys 1-8, right-click on the waveform, or controller pads
- Hot and memory cues shown on the waveform in their colors, toggled on or off
- Beat loops and beat jumps, with quantize to the beat grid
- Beat grids edited on the waveform or from the controller; cues follow the grid

### rekordbox

- Playlists, their order, cues and genres sync both ways with rekordbox while it is closed
- A playlist deleted on one side is deleted on the other
- Tag edits reach rekordbox, and a trashed track is removed from it
- rekordbox playlists can be imported
- Edited beat grids are written back to rekordbox
- Renamed, moved or converted files keep their rekordbox entry and cues
- The rekordbox library is backed up before each write; files rekordbox uses are never moved

### USB and DJ System

- Export a playlist, a folder or the whole playlist tree to both rekordbox libraries on a USB drive
- Re-export to repair stale waveform preview paths and skip unchanged analysis files
- Import tracks and playlists into a Mac crate with cues, saved loops and beat grids. Modulr reuses matching tracks and shows progress beside the drive
- Edit Player and Mixer profiles in **Settings > DJ System**, apply supported controls to Modulr or send a profile to rekordbox or USB

[USB and DJ System walkthrough](assets/user-guide.md#usb-drives)

### Sockseek

- Get a track by `Artist - Title`, preview ranked sources
- Optional auto analyze, rename and artwork on each download
- Bulk download from a pasted list, a text or CSV file, or a Spotify playlist link (needs a Spotify developer app)

## Screenshots

Single deck:

![Single deck](assets/img/modulr-single-deck.png)

Mixer view:

![Mixer view](assets/img/modulr-mixer.png)

Deck screen:

![Deck screen](assets/img/modulr-deck-screen.png)

Deck screen track list:

![Deck screen track list](assets/img/modulr-deck-screen-tracks.png)

![DJ System showing the Player profile and USB export controls](assets/img/modulr-dj-system.png)

![Update Available prompt with Release notes and Update](assets/img/modulr-update.png)

## Components

- **Modulr.app**: entry point to the system. SwiftUI interface for browsing folders, playlists and favorites, tagging tracks and playback. Calls the Python toolkit for analysis and SQLite for persistence.
- **scripts/analyze.py**: detects BPM and key (Essentia, madmom, librosa fallback) and measures loudness (ffmpeg `volumedetect`).
- **TagService**: reads and writes tags, renames files to the chosen naming format, fetches artwork and genres via the iTunes API.
- **PlaylistStore / RecentsStore**: SQLite persistence for playlists, favorites and recents.
- **SockseekRunner / SoulseekClient**: drives the [`sockseek`](https://github.com/fiso64/sockseek) CLI to find and download tracks from Soulseek, one job at a time, with the password kept in an owner-only file.

All app-to-toolkit communication runs through subprocess calls to `analyze.py`; Soulseek downloads run through subprocess calls to `sockseek`.

## Storage

Modulr stores the library in a local SQLite database. Network features include iTunes lookups, Sockseek downloads and update checks.

- `playlists` + `playlist_tracks`: ordered track URLs per playlist, soft-deleted via `deleted_at`
- Recents and favorite folders/tracks persisted the same way
- `cues`: hot cues, memory cues and the CUE point per track

The standalone DMG supports Apple silicon Macs running macOS 14 Sonoma or later. Open the DMG, drag **Modulr** to **Applications**, then open it from there. Choose **Modulr > Check for Updates…** when both decks and the recorder are idle.

## Running the Project from Source

### Stack

- Swift + SwiftUI, AVFoundation, Accelerate
- Python (essentia, madmom, librosa, ffmpeg, mutagen)
- macOS 14 (Sonoma) or later, Xcode command line tools, Homebrew, [just](https://github.com/casey/just)
- Optional: [Sockseek](https://github.com/fiso64/sockseek) installed as `sockseek` in `/usr/local/bin` or `/opt/homebrew/bin` for Soulseek downloads

### 1. Set up dependencies

```bash
git clone https://github.com/johnshields/modulr.git
cd modulr
just install
```

This installs dependencies through Homebrew and pip, then installs or updates Sockseek. If runtime dependencies are missing during a build or reboot, Modulr asks before installing them. Switch rekordbox sync and Sockseek on or off in **Modulr > Settings**.

### 2. Build and install

```bash
bash scripts/run.sh --install
```

Builds a release binary, wraps it as `Modulr.app`, installs to `/Applications` and launches it.

### 3. Package a release

```bash
bash scripts/package.sh
```

Packaging requires Apple silicon, [uv](https://docs.astral.sh/uv/), Sockseek on the build path and an internet connection. The DMG includes a private Python runtime, analysis packages, FFmpeg, FFprobe and Sockseek. The app uses ad hoc signing by default. For Developer ID signing and notarisation, set `DEVELOPER_ID` and `NOTARY_PROFILE`.

### Commands

```bash
just install  # dependencies, rekordbox and Sockseek setup
just reboot   # rebuild, quit and relaunch the installed app once downloads and analysis finish
just build    # debug build
just test     # Python unit tests
just log      # follow the Sockseek log
just reset    # delete the local database (playlists, recents, settings), asks first
just release  # package, publish and merge the cask bump as the next version, from main, asks first
```

### Homebrew

```bash
brew tap fromlost/modulr https://github.com/johnshields/modulr
brew trust fromlost/modulr
brew install --cask modulr
```

## User guide

Open **Help > Modulr Help** in the app or read the [user guide](assets/user-guide.md) for a walkthrough with screenshots.

See [assets/history.md](assets/history.md) for the main window at each release.

## License

[MIT](LICENSE)

The Sockseek logo in `Modulr/Resources/sockseek-logo.svg` is from [fiso64/sockseek](https://github.com/fiso64/sockseek) and stays under that project's AGPL-3.0 license.
