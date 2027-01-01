# Modulr User Guide

Less admin, more mixing. An open-source DJ toolkit for Mac to tidy your library, check audio quality and record your sets.

![Modulr playing The Shape of Things to Come from glossy_rototom with Echo and recording active](img/modulr_v1.0.26.png)

## Installation

The standalone installer supports Apple silicon Macs running macOS 14 Sonoma or later. Open the DMG, drag **Modulr** into **Applications**, then open it from there. No Homebrew or Terminal setup is needed.

If macOS blocks a trusted download, go to **System Settings → Privacy & Security → [Open Anyway](https://support.apple.com/guide/mac-help/mh40617/mac)**.

On first launch, rekordbox sync starts enabled if rekordbox is installed. Sockseek is included and starts enabled. Sign in with a Soulseek account to download tracks. Change either option in **Modulr > Settings**. Updates keep saved choices.

When an update is ready, Modulr waits until both decks and the recorder are idle before showing **Update Available**. Choose **Release notes** to see what changed in that version on GitHub.

![Update Available prompt with Release notes and Update](img/modulr-update.png)

Choose **Update**, then **Install Update**. When the download finishes, choose **Install and Relaunch**. To check manually, choose **Modulr > Check for Updates…**.

Open this guide from **Help > Modulr Help** or **Modulr > About Modulr > User Guide**.

## Contents

- [The main window](#the-main-window)
- [Getting started](#getting-started)
- [Analyzing tracks](#analyzing-tracks)
- [Harmonic mixing](#harmonic-mixing)
- [Per-track actions](#per-track-actions)
- [Quality and the spectrum](#quality-and-the-spectrum)
- [Playlists and favorites](#playlists-and-favorites)
- [Edit menu](#edit-menu)
- [USB drives](#usb-drives)
- [DJ System](#dj-system)
- [Decks and mixer](#decks-and-mixer)
- [Cues, loops and jumps](#cues-loops-and-jumps)
- [Beat grids](#beat-grids)
- [Controller](#controller)
- [Deck screens](#deck-screens)
- [rekordbox](#rekordbox)
- [Sockseek](#sockseek)

## The main window

- **Sidebar** (left): Favorites (starred tracks and folders), Crate (open a
  folder, jump to recents), Playlists, USB, Recordings and Seek. The active
  source is blue for folders, green for playlists, orange for USB and red for favourites.
- **Waveform** (top): an RGB render where bass reads red, mids green, and treble
  blue. The red line is the playhead. A green-amber-red meter sits on the right.
  The artwork beside it shows the live BPM and key.
- **Mixer row**: deck A's side of the mixer.
- **Transport**: the pads, Quantize, Record, the **Mixer** switch, AutoPlay,
  Shuffle, Analyze, and Loudness.
- **Track table**: name, artist, genre, BPM, key, duration, type and date added.
  Folders sort newest-added first; playlists sort by track number.

## Getting started

1. Click **+** beside **Crate** in the sidebar and choose a folder of audio.
2. Supported formats: MP3, M4A, AAC, WAV, AIFF, FLAC.
3. Click once to select a track. Double-click or press Return to play it.
4. To hide a crate, right-click it and choose **Remove from Crates**. The folder and its files stay on disk.

## Analyzing tracks

![Analyze menu](img/modulr-analyse.png)

In single-deck view, click the waveform and magnifying glass button to open **Analyze**.

- Choose **Current Track** or **Whole Folder** to detect BPM and key.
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
- Star a track to add it to **Favorites > Tracks**; star a folder to pin it.
- Reorder a playlist with **Edit Order**, or **Move…** its tracks into one folder.
- In **Edit Order**, the **Sort** menu orders by **Key** around the Camelot wheel, so neighbors mix in key, or by **BPM up** or **down, keys matched**, which climbs or falls in tempo and keeps matching keys together.
- **Re-analyze…** force-redetects BPM and key, writing a filename backup first.
- Right-click a track and choose **Find Clean Version…** to search Soulseek for a lossless or 320 kbps copy of the same length; other lengths are offered with a warning when there is none. Play both to compare, then **Replace**; cues, the beat grid and playlists stay with the track, and **Keep tags** copies its tags and artwork across.
- Playlists, favorites and recents are kept in a local SQLite database.

## Edit menu

Click the track table first. In a search box, the same shortcuts edit text.

| Command | Shortcut | Effect |
| --- | --- | --- |
| Select All | ⌘A | Select all visible rows, including filtered results. |
| Copy | ⌘C | Copy the selected file references in display order. |
| Cut | ⌘X | Copy the selection and remove it from the local playlist. The files stay on disk. |
| Paste | ⌘V | Append supported audio files to the open local playlist, skipping paths already in it. |
| Undo | ⌘Z | Reverse a playlist, playlist folder, cue or beat grid edit. |
| Redo | ⇧⌘Z | Reapply the edit. |

Use **Cut** and **Paste** in local playlists only. To keep tracks on the Mac after ejecting a USB drive, use **Import to Crate**. Undo restores playlist membership and order. It does not reverse file moves or changes to audio tags.

## USB drives

Expand a drive under **USB** to browse its playlists. The **+** beside the drive opens its import, export and eject menu.

- To import **selected tracks**, right-click the selected rows in a USB playlist and choose **Import to Crate**. Pick a crate or **Choose Folder…**.
- To import **one playlist**, right-click its name on the drive and pick a destination under **Import to Crate**. Modulr copies the audio into the crate and adds the playlist under **Playlists**.
- To import the **whole drive**, choose **+ > Import All** beside the drive and select a destination. Watch the counter beside the drive or open the destination crate to see tracks arrive.

Modulr reuses matching tracks in the destination and imports available cues, saved loops and beat grids. Existing local cues and grid edits take priority.

To export one playlist or folder, right-click it under **Playlists** and choose **Export to USB**. For everything in sidebar order, choose **+ > Export All** beside the drive or **+ > Export All to USB** beside **Playlists**.

The first export sets up a blank FAT32, exFAT or Mac-formatted drive. If rekordbox is open, choose **Quit rekordbox and Export** to let Modulr update both device libraries. Re-exporting can restore blank previews caused by stale analysis paths. Unchanged analysis files are skipped.

Right-click a USB playlist and choose **Remove from USB** to remove only the playlist. When transfers finish, choose **+ > Eject** beside the drive.

## DJ System

![DJ System preferences](img/modulr-dj-system.png)

1. Choose **+ > Import DJ System…** beside a rekordbox USB. Modulr saves a profile on the Mac under the drive name.
2. Open **Settings > DJ System > My Settings**. Select the profile and edit **Player** or **Mixer**. Changes save locally.
3. At the bottom of any DJ System page, choose **Apply to Modulr**, **Apply to rekordbox…** or **Export to USB**. Confirm the destination before writing. Only **Player** and **Mixer** settings go to USB.

Supported controls include master tempo, quantise, tempo range, beat jump size and the crossfader curve. To review a profile before applying it, turn off **Apply supported settings to Modulr on import** under **Device** before importing.

Choose the column beside track titles in **General**. Use **Browse** to arrange **Category** and **Sort**. These choices stay on the Mac. Find USB backups under **Device > Show USB Backups**.

## Decks and mixer

![Mixer view](img/modulr-mixer.png)

- Choose **View > Mixer** or click the sliders button beside Record to show both decks.
- Right-click a track and choose **Load on Deck A** or **Load on Deck B**. Stop the destination deck before replacing a track.
- Drag a knob up or down to turn it. Double-click to reset it. If the tempo label shortens, hover over it for the full readout.
- Drag a track onto a deck's waveform to load it, in single deck too. In mixer view a playing deck keeps its track.
- In **Modulr > Settings > Mixer**, choose a **Recording format** (WAV, AIFF, FLAC, M4A or MP3) and a **Recordings folder**.
- Click **Record** to capture the master mix. The button flashes while recording. Click it again to stop, then open **Recordings > All Mixes** to find the take.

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

Use **View > Show Deck Screen** (⇧⌘D) to show the decks on a separate display. Set it up
in **Settings > Screens**. Press ⇧⌘L to switch between decks and the track list, or ⇧⌘B to browse crates and playlists. In full screen, the arrow keys browse the track list and Return loads
the selected track on an empty deck, or else the first stopped one. The display
stays awake while a deck screen is shown, unless that is turned off in Settings.

![Deck screen showing the track list](img/modulr-deck-screen-tracks.png)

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
