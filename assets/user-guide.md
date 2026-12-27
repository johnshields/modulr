# Modulr User Guide

Modulr is a native macOS companion for DJs. It analyzes, tags, and organizes a
music library for harmonic mixing, with rekordbox-style RGB waveforms and
spectrograms, and plays it on two decks through a software mixer.

![Modulr main window](img/modulr_v_2.png)

## The main window

- **Sidebar** (left): Favorites (starred tracks and folders), Crate (open a
  folder, jump to recents), Playlists, and Seek. The accent color follows the
  active source: blue for folders, green for playlists, red for favorites.
- **Waveform** (top): an RGB render where bass reads red, mids green, and treble
  blue. The red line is the playhead. A green-amber-red meter sits on the right.
  The artwork beside it shows the live BPM and key.
- **Mixer row**: deck A's side of the mixer.
- **Transport**: the pads, Quantize, Record, the **Mixer** switch, AutoPlay,
  Shuffle, Analyze, and Loudness.
- **Track table**: name, artist, BPM, key, duration, type, and date added.
  Folders sort newest-added first; playlists sort by track number.

## Getting started

1. Click **+** beside **Crate** in the sidebar and choose a folder of audio.
2. Supported formats: MP3, M4A, AAC, WAV, AIFF, FLAC.
3. Select any track to play it. Use the transport controls or the waveform to
   scrub.

## Analyzing tracks

![Analyze menu](img/modulr-analyse.png)

Open the **Analyze** menu to detect BPM and key:

- **Current Track** or **Whole Folder**.
- **Rename file after analyze** writes the DJ-format name `title_KEY_BPM`.
- **Reset Names (clean)** strips the `_KEY_BPM` suffix back off.

Toggle **Un-analyzed** (top right) to show only tracks missing BPM or key, then
analyze them in one pass. The filter clears itself once none remain.

## Harmonic mixing

While a track plays, keys that are Camelot-compatible with it are highlighted in
**green** in the Key column, so the next track to mix into is obvious at a glance.

## Per-track actions

![Track context menu](img/modulr-options.png)

Right-click any track:

- **Edit Track Info** opens the tag editor (title prefills from the filename for
  untagged tracks).
- **Re-analyze BPM/Key** and **Show Spectrum**.
- **Convert to MP3**, **Brighten Track**, **Normalize Loudness**, and
  **Trim End Silence** (cuts trailing silence over ten seconds).
- **Add to Playlist**, **Show in Finder**, **Move to Trash**.

## Quality and the spectrum

![Spectrum view](img/modulr-spectrum.png)

Every track gets a quality verdict in the Type column, derived from its spectral
cutoff:

- **Crisp**: full-bandwidth source.
- **Punchy**: 320 kbps MP3 or transparent AAC.
- **Muddy**: likely 192 to 256 kbps.
- **Cooked**: likely 128 kbps or below.

**Show Spectrum** opens a full spectrogram. Color encodes energy (black for
silence rising to red at the loudest), and the footer reports the detected
cutoff frequency.

## Playlists and favorites

- Click **+** beside **Playlists** in the sidebar, then drag tracks onto the new playlist, or use **Add Tracks…** to pick a folder and tick tracks in bulk.
- Star a track to add it to **Favorites > Tracks**; star a folder to pin it.
- Reorder a playlist with **Edit Order**, or **Move…** its tracks into one folder.
- **Re-analyze…** force-redetects BPM and key, writing a filename backup first.
- Playlists, favorites and recents are kept in a local SQLite database.

## Decks and mixer

![Mixer view](img/modulr-mixer.png)

- Turn on **Mixer** in the transport row for two decks side by side.
- Drag a track onto a deck to load it.
- **Record** (the circle button) records the master mix to a WAV file and flashes while it runs.

## Cues, loops and jumps

- Pads **A** to **H**: click to set a hot cue or play from it, Shift-click to clear it.
- **MEMORY** sets a memory cue; the arrows go to the one before or after on a stopped deck, or on a playing one when that is turned on in Settings.
- **4**, **8** and **16** loop that many beats; **RELOOP** leaves or returns to the loop.
- **CUE** (the circled button beside play): plays from the CUE point while held and jumps back to it when let go. On a stopped deck away from the CUE point, it sets the CUE point there first. Shift-click goes back to the start of the track.
- **Quantize** (the metronome button) lands new cues and loop ends on the nearest beat.

## Controller

A Pioneer DDJ-FLX4 or DDJ-800 plays Modulr as two CDJ-style decks.
**SHIFT** + **CUE** goes back to the start of the track.

## Deck screens

![Deck screen](img/modulr-deck-screen.png)

An external display can show the decks, the mixer and a track list. Set it up
in Settings > Deck Screen. Shift-Command-L switches between the decks and the
track list. In full screen, the arrow keys browse the track list and Return loads
the selected track on the first stopped deck. The display stays awake while a deck
screen is shown, unless that is turned off in Settings.

## rekordbox

Turn on sync in Settings > rekordbox. Playlists, cues and genres sync both ways
while rekordbox is closed, and its library is backed up before each write.

## Sockseek

Turn it on in Settings > Sockseek, then open **Sockseek** in the sidebar. Search
as `Artist - Title` and click **Get Best**.
