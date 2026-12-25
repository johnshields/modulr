# Modulr

Open-source DJ companion for macOS, built with Swift and SwiftUI, that detects BPM and key, tags and renames tracks in DJ format, and manages playlists and favorites.
Audio analysis runs through a Python toolkit invoked as a subprocess; playlists, favorites and recents are persisted to a local SQLite database.

![Modulr](assets/img/modulr_v_2.png)

## Components

- **Modulr.app**: entry point to the system. SwiftUI interface for browsing folders, playlists and favorites, tagging tracks and playback. Calls the Python toolkit for analysis and SQLite for persistence.
- **scripts/analyze.py**: detects BPM and key (Essentia, madmom, librosa fallback) and measures loudness (ffmpeg `volumedetect`).
- **TagEditor / TagService**: reads and writes tags, renames files to the chosen naming format, fetches artwork and genres via the iTunes API.
- **PlaylistStore / RecentsStore**: SQLite persistence for playlists, favorites and recents.
- **SockseekRunner / SoulseekClient**: drives the [`sockseek`](https://github.com/fiso64/sockseek) CLI to find and download tracks from Soulseek, one job at a time, with the password kept in an owner-only file.

All app-to-toolkit communication runs through subprocess calls to `analyze.py`; Soulseek downloads run through subprocess calls to `sockseek`.

## Storage

Local SQLite database, no server, no network calls beyond the iTunes artwork and genre lookup and Sockseek downloads:

- `playlists` + `playlist_tracks`: ordered track URLs per playlist, soft-deleted via `deleted_at`
- Recents and favorite folders/tracks persisted the same way
- `cues`: hot cues, memory cues and the CUE point per track

## Running the Project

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

One-time brew + pip dependencies, then installs or updates Sockseek. Asks nothing: rekordbox sync and Sockseek are switched on and off in Modulr > Settings.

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

### Commands

```bash
just install  # dependencies, rekordbox and Sockseek setup
just reboot   # rebuild, quit and relaunch the installed app once downloads and analysis finish
just build    # debug build
just test     # Python unit tests
just log      # follow the Sockseek log
just reset    # delete the local database (playlists, recents, settings), asks first
```

### Homebrew

```bash
brew install --cask fromlost/modulr/modulr
```

## User guide

See [assets/user-guide.md](assets/user-guide.md) for a walkthrough with screenshots.

## Features

- BPM + key detection, Camelot-compatible key highlighting, search by title, key or BPM
- Tag editor with iTunes artwork finder
- DJ-format rename, `title_KEY_BPM` by default; format, case, key notation and brackets set in Settings
- Genres filled from iTunes (credited artist only), set by hand or in bulk, messy tags tidied
- Loudness measure and match, tempo + pitch bake
- Bulk move, add and re-analyze tracks via sortable track-picker sheets
- Playlists, favorites and recents in a local SQLite database; new playlists open with a suggested name
- rekordbox-style RGB waveform and spectrogram with cutoff quality verdict; hot and memory cues shown in their colors, toggled on or off
- Hot cues, memory cues and a saved CUE point set in Modulr: keys 1-8, right-click on the waveform, or controller pads
- Pioneer DDJ-FLX4 or DDJ-800 as two CDJ-style decks: play, cue, sync to the other deck, tempo in 6, 10, 16% or wide ranges with Master Tempo to keep the key, jog scratch and nudge, browse, load to either deck, loop in, out and reloop, and pads for hot cues, beat loops and beat jumps
- Software mixer for both decks: trim, 3-band EQ, channel faders, crossfader, master and a color effect per channel (filter, dub echo, space, crush), with headphone cue on a controller's second output pair; a Mixer switch shows it without a controller, and REC records the master mix to a WAV file
- Mixer view: both decks side by side over stacked beat-matching waveforms and a phase meter; each deck's hot cue, beat loop and beat jump pads in the bottom bar, with quantize to the beat grid; drag a track onto a deck to load it, drag a zoomed waveform to scratch it like a jog, scroll or pinch to zoom
- Deck screens on an external display: zoomed and whole-track waveforms, BPM, tempo, key, time, beat counter and phase meter per deck, the mixer, and a track list for browsing; a corner button or the browse knob press switches between them
- Open With integration (single-instance window)
- Sockseek screen: get a track by `Artist - Title`, preview ranked sources, optional auto analyze, rename and artwork on each download
- Find duplicate tracks in a crate, with bitrate and quality side by side; files rekordbox uses are never moved
- Playlists, cues and genres sync both ways with rekordbox while it is closed; rekordbox playlists can be imported; renamed, moved or converted files keep their rekordbox entry and cues; the rekordbox library is backed up before each write
- BPM and key from Modulr's analyzer, or from rekordbox first with decimals
- Bulk download from a pasted list, a text or CSV file, or a Spotify playlist link (needs a Spotify developer app)

Single deck:

![Single deck](assets/img/modulr-single-deck.png)

Mixer view:

![Mixer view](assets/img/modulr-mixer.png)

Deck screen:

![Deck screen](assets/img/modulr-deck-screen.png)

Deck screen track list:

![Deck screen track list](assets/img/modulr-deck-screen-tracks.png)

## License

[MIT](LICENSE)

The Sockseek logo in `Modulr/Resources/sockseek-logo.svg` is from [fiso64/sockseek](https://github.com/fiso64/sockseek) and stays under that project's AGPL-3.0 license.
