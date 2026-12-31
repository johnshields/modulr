# Modulr User Guide

Modulr is a native macOS companion for DJs. It analyzes, tags, and organizes a
music library for harmonic mixing, with rekordbox-style RGB waveforms and
spectrograms, and plays it on two decks through a software mixer.

![Modulr main window](img/modulr_v1.0.14.png)

## Contents

- [The main window](#the-main-window)
- [Getting started](#getting-started)
- [Analyzing tracks](#analyzing-tracks)
- [Harmonic mixing](#harmonic-mixing)
- [Per-track actions](#per-track-actions)
- [Quality and the spectrum](#quality-and-the-spectrum)
- [Playlists and favorites](#playlists-and-favorites)
- [Decks and mixer](#decks-and-mixer)
- [Cues, loops and jumps](#cues-loops-and-jumps)
- [Beat grids](#beat-grids)
- [Controller](#controller)
- [Deck screens](#deck-screens)
- [rekordbox](#rekordbox)
- [Sockseek](#sockseek)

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

- Click **+** beside **Playlists** in the sidebar, then drag tracks onto the new playlist, or use **Add Tracks…** to pick a crate or a folder and tick tracks in bulk.
- Drag a playlist or folder in the sidebar to put them in any order: drop on the top or bottom half of a playlist to go before or after it, on a folder to go inside it, or on the **Playlists** heading to move to the top level.
- **+** beside **Playlists** also has **Export All to USB**, which sends every playlist to a rekordbox USB in sidebar order.
- Right-click a playlist on a USB and choose **Remove from USB** to take it off the drive; its tracks stay there.
- An export writes both libraries on the drive, so rekordbox and every player list the same. Close rekordbox first.
- A blank FAT32, exFAT or Mac-formatted drive shows under **USB** too. The first export sets it up, with no rekordbox step.
- Star a track to add it to **Favorites > Tracks**; star a folder to pin it.
- Reorder a playlist with **Edit Order**, or **Move…** its tracks into one folder.
- In **Edit Order**, the **Sort** menu orders by **Key** around the Camelot wheel, so neighbors mix in key, or by **BPM up** or **down, keys matched**, which climbs or falls in tempo and keeps matching keys together.
- **Re-analyze…** force-redetects BPM and key, writing a filename backup first.
- Right-click a track and choose **Find Clean Version…** to search Soulseek for a lossless or 320 kbps copy of the same length; other lengths are offered with a warning when there is none. Play both to compare, then **Replace**; cues, the beat grid and playlists stay with the track, and **Keep tags** copies its tags and artwork across.
- Playlists, favorites and recents are kept in a local SQLite database.

## Decks and mixer

![Mixer view](img/modulr-mixer.png)

- Turn on **Mixer** in the transport row for two decks side by side.
- Drag a track onto a deck's waveform to load it, in single deck too. In mixer view a playing deck keeps its track.
- **Record** (the circle button) records the master mix to a WAV file and flashes while it runs.

## Cues, loops and jumps

- Pads **A** to **H**: click to set a hot cue or play from it, Shift-click to clear it.
- **Smart Cues…** above a track list, or in the track menu, sets hot cues in bulk on tracks that have no cues yet: **A** first beat, **B** intro end, **C** breakdown 1, **D** drop 1, **E** breakdown 2, **F** drop 2, **G** outro, **H** 8 bars before the end. Cues stay at least 8 bars apart, and a place it cannot find gets a cue on a phrase between its neighbors when there is room. In a playlist, or from the track menu, **Replace existing hot cues** also redoes tracks that already have cues.
- **MEMORY** sets a memory cue; the arrows go to the one before or after on a stopped deck, or on a playing one when that is turned on in Settings.
- **4**, **8** and **16** loop that many beats; **RELOOP** leaves or returns to the loop.
- **CUE** (the circled button beside play): plays from the CUE point while held and jumps back to it when let go. On a stopped deck away from the CUE point, it sets the CUE point there first. Shift-click goes back to the start of the track.
- **Quantize** (the metronome button) lands new cues and loop ends on the nearest beat.

## Beat grids

![Beat grid controls](img/modulr-beat-grid.png)

- Right-click the waveform and choose **Set Beat Here** to put a beat at that point. On a track with a BPM but no grid, this makes one.
- The same menu has **Shift Earlier**, **Shift Later**, **BPM Down**, **BPM Up**, **Halve BPM**, **Double BPM** and **Reset Grid**.
- The sliders button on the waveform opens the same shift and BPM controls, beside the cue and grid toggles.
- Cues move with the grid and go back when it is reset.
- With rekordbox sync on, edited grids are written to rekordbox, which is backed up first.

## Controller

A Pioneer DDJ-FLX4 or DDJ-800 plays Modulr as two CDJ-style decks.
**SHIFT** + **CUE** goes back to the start of the track.

Hold the browse knob down for a second for grid adjust, and again to leave it.
The jog ring shifts the grid, the jog top steps its BPM, **CUE** sets a beat at
the CUE point, making a grid when the track has a BPM but none, and
**SHIFT** + **CUE** resets the grid.

**Jog adjust** in Settings > Decks sets how far a turn of the jog wheel bends the
tempo, from light to heavy.

## Deck screens

![Deck screen](img/modulr-deck-screen.png)

An external display can show the decks, the mixer and a track list. Set it up
in Settings > Screens. Shift-Command-L switches between the decks and the
track list. In full screen, the arrow keys browse the track list and Return loads
the selected track on an empty deck, or else the first stopped one. The display
stays awake while a deck screen is shown, unless that is turned off in Settings.

## rekordbox

Turn on sync in Settings > rekordbox. Playlists, their order, cues and genres sync
both ways while rekordbox is closed, and its library is backed up before each write.

- A playlist deleted in Modulr or in rekordbox is deleted in the other.
- Tags edited in Modulr replace rekordbox's for that track.
- A track moved to the Trash in Modulr is removed from rekordbox with its cues.

## Sockseek

Turn it on in Settings > Seek, then open **Sockseek** in the sidebar. Search
as `Artist - Title` and click **Get Best**. **Best Only** keeps results to
lossless or 320 kbps from users with a free slot; turn it off to see them all.
