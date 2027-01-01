# Modulr User Guide

Less admin, more mixing. An open-source DJ toolkit for Mac to tidy your library, check audio quality and record your sets.

![Modulr playing The Shape of Things to Come from glossy_rototom with Echo and recording active](img/modulr_v1.0.26.png)

## Installation

Modulr runs on Apple silicon Macs with macOS 14 Sonoma or later. Open the DMG, drag **Modulr** into **Applications** and open it from there.

If macOS blocks a trusted download, go to **System Settings → Privacy & Security → [Open Anyway](https://support.apple.com/guide/mac-help/mh40617/mac)**.

Sockseek starts enabled. If rekordbox is installed, sync starts enabled too. Change either in **Modulr > Settings**. Updates keep these settings.

**Update Available** appears when both decks and the recorder are idle. **Release notes** opens the changes for that version on GitHub.

![Update Available prompt with Release notes and Update](img/modulr-update.png)

Choose **Update**, then **Install Update**. Once downloaded, choose **Install and Relaunch**. To check manually, use **Modulr > Check for Updates…**.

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

- The sidebar highlights the name of the active folder, playlist or USB source.
- The **waveform** shows bass in red, mids in green and treble in blue. The red line marks the playhead. The meter sits on the right, beside the artwork, BPM and key.
- The **mixer row** controls Deck A. Below it are the pads, Quantize, Record, Mixer, AutoPlay, Shuffle, Analyze and Loudness.
- The **track table** lists the newest tracks first in folders and follows track numbers in playlists.

## Getting started

1. Click **+** beside **Crate** and choose a folder of MP3, M4A, AAC, WAV, AIFF or FLAC files.
2. Double-click a track to play it, or select it and press Return.

Right-click a crate and choose **Remove from Crates** to hide it. The folder and files stay on disk.

## Analyzing tracks

![Analyze menu](img/modulr-analyse.png)

In single-deck view, click the waveform and magnifying glass icon to open **Analyze**.

- Choose **Current Track** or **Whole Folder** to detect BPM and key.
- Turn on **Rename file after analyze**. For names like `lifetime (remix) [F, 127]`, set **Filename** and **Brackets** in **Settings > Analysis**.
- **Reset Names (clean)** removes the key and tempo from filenames.

**Un-analyzed** shows only tracks missing BPM or key. The filter clears when none remain.

## Harmonic mixing

While a track plays, the **Key** column shows compatible keys in bold green using the Camelot wheel.

## Per-track actions

![Track context menu](img/modulr-options.png)

Right-click a track to open its menu.

- **Edit Track Info…** opens the tag editor. For untagged tracks, the filename fills in the title.
- Use **Re-analyze BPM/Key** or **Show Spectrum** to check a track.
- **Convert to MP3…**, **Brighten Track…** and **Normalize Loudness…** change the audio. **Trim End Silence** removes trailing silence longer than ten seconds.
- Choose **Add to Playlist**, **Show in Finder** or **Move to Trash** to organise files.

## Quality and the spectrum

![Spectrum view](img/modulr-spectrum.png)

The **Type** column estimates audio quality from the track’s high-frequency cut-off.

- **Crisp** indicates full bandwidth.
- **Punchy** suggests 320 kbps MP3 or high-quality AAC.
- **Muddy** suggests 192 to 256 kbps.
- **Cooked** suggests 128 kbps or less.

Choose **Show Spectrum** to see the spectrogram. Black marks silence and red marks the loudest sounds. The cut-off frequency appears below.

## Playlists and favorites

Click **+** beside **Playlists**. Drag tracks onto the new playlist or use **Add Tracks…** to select several from a crate or folder.

- Drag playlists and folders in the sidebar. Drop on the top or bottom half of a playlist to place an item before or after it. Drop on a folder to move it inside, or on **Playlists** to return it to the top level.
- Star a track to add it to **Favorites > Tracks**. Star a folder to pin it. Modulr saves playlists, favourites and recents on the Mac.
- In **Edit Order > Sort**, choose **Key** to follow the Camelot wheel. **BPM up, keys matched** and **BPM down, keys matched** group compatible keys as the tempo rises or falls.
- **Move…** gathers the playlist’s files in one folder. **Re-analyze…** backs up filenames before checking BPM and key again.

Right-click a track and choose **Find Clean Version…** to search Soulseek for a lossless or 320 kbps copy. Modulr warns if only different lengths are available. Compare both tracks, then choose **Replace**. Cues, beat grids and playlists carry over. Select **Keep tags** to copy tags and artwork too.

## Edit menu

Click the track table first. In a search box, the same shortcuts edit text.

| Command | Shortcut | Effect |
| --- | --- | --- |
| Select All | ⌘A | Select all visible rows. |
| Copy | ⌘C | Copy file references in display order. |
| Cut | ⌘X | Copy tracks and remove them from the playlist. Files stay on disk. |
| Paste | ⌘V | Add audio files to the open playlist, skipping duplicate paths. |
| Undo | ⌘Z | Reverse a playlist, playlist folder, cue or beat grid edit. |
| Redo | ⇧⌘Z | Reapply the edit. |

**Cut** and **Paste** work only in local playlists. For USB tracks, use **Import to Crate**. **Undo** restores playlist tracks and their order. It can’t reverse file moves or tag edits.

## USB drives

Expand a drive under **USB** to browse its playlists. Click **+** beside the drive to import, export or eject.

- Right-click selected tracks in a USB playlist and choose **Import to Crate**. Pick a crate or **Choose Folder…**.
- For a whole playlist, right-click its name and pick a destination under **Import to Crate**. The audio goes into the crate and the playlist appears under **Playlists**.
- For the whole drive, choose **+ > Import All** and pick a destination. The counter beside the drive shows progress.

Modulr reuses matching tracks and imports cues, saved loops and beat grids. Local cues and grid edits take priority.

Right-click a playlist or folder and choose **Export to USB**. To export everything in sidebar order, choose **+ > Export All** beside the drive or **+ > Export All to USB** beside **Playlists**.

The first export sets up a blank FAT32, exFAT or Mac-formatted drive. If rekordbox is open, choose **Quit rekordbox and Export** to update both device libraries. Exporting again can fix blank previews and skips unchanged analysis files.

**Remove from USB** in the playlist’s right-click menu removes only the playlist. Once transfers finish, choose **+ > Eject**.

## DJ System

![DJ System preferences](img/modulr-dj-system.png)

To review a profile before applying it, turn off **Apply supported settings to Modulr on import** in **Settings > DJ System > Device**.

1. Choose **+ > Import DJ System…** beside a rekordbox USB. Modulr saves the profile on the Mac under the drive name.
2. In **DJ System > My Settings**, select the profile and edit **Player** or **Mixer**. Changes save locally.
3. At the foot of any DJ System page, choose **Apply to Modulr**, **Apply to rekordbox…** or **Export to USB**. Check the destination before confirming. Only **Player** and **Mixer** settings go to USB.

**General** sets the column beside track titles. **Browse** sets the order of **Category** and **Sort**. Both choices stay on the Mac. Find backups under **Device > Show USB Backups**.

## Decks and mixer

![Mixer view](img/modulr-mixer.png)

- Choose **View > Mixer** or click the sliders beside **Record** to show both decks.
- Drag a track onto a waveform in either view. In the mixer, stop the deck first. You can also right-click a track and choose **Load on Deck A** or **Load on Deck B**.
- Drag knobs up or down. Double-click to reset. Hover over a shortened tempo label to see the full value.
- In **Settings > Mixer**, choose a **Recording format** (WAV, AIFF, FLAC, M4A or MP3) and a **Recordings folder**.
- Click **Record** to capture the master mix. Click the flashing button to stop. Find the recording under **Recordings > All Mixes**.

## Cues, loops and jumps

- Click a pad from **A** to **H** to set or play a hot cue. Shift-click to clear it.
- Hold **CUE** to play from the cue point. Release to return. On a stopped deck, pressing **CUE** elsewhere sets a new point. Shift-click to return to the start.
- **MEMORY** saves a cue. Use the arrows to jump between cues on a stopped deck. Enable jumps during playback in Settings.
- **4**, **8** and **16** loop that many beats. **RELOOP** exits or resumes the loop.
- **Quantize** snaps new cues and loop ends to the nearest beat.

Choose **Smart Cues…** above the track list or in the track menu to set hot cues in bulk. Tracks with cues are skipped unless you select **Replace existing hot cues** in a playlist or the track menu.

| Pad | Cue point |
| --- | --- |
| A | First beat |
| B | End of the intro |
| C | First breakdown |
| D | First drop |
| E | Second breakdown |
| F | Second drop |
| G | Start of the outro |
| H | Eight bars from the end |

Modulr keeps cues at least eight bars apart. If it can’t find a section, it uses a nearby phrase where there’s room.

## Beat grids

![Beat grid controls](img/modulr-beat-grid.png)

- Right-click the waveform and choose **Set Beat Here**. This creates a grid if the track has a BPM but no grid.
- Use the same menu or the waveform sliders to shift the grid or adjust, halve or double the BPM.
- Cues follow the grid. **Reset Grid** moves them back.
- With sync on, Modulr backs up the rekordbox library before saving grid edits to it.

## Controller

On a Pioneer DDJ-FLX4 or DDJ-800, **SHIFT** + **CUE** returns to the start of the track. **Settings > Decks > Jog adjust** controls how much the jog wheel bends the tempo.

Hold the browse knob for a second to enter or leave grid adjustment. In this mode, turn the ring to shift the grid or the top to adjust BPM. **CUE** sets a beat at the cue point. **SHIFT** + **CUE** resets the grid.

## Deck screens

![Deck screen](img/modulr-deck-screen.png)

Choose a display in **Settings > Screens**, then **View > Show Deck Screen** (⇧⌘D). The display stays awake by default.

- Press ⇧⌘L to switch between decks and the track list, or ⇧⌘B to browse crates and playlists.
- In full screen, select a track with the arrow keys. Return loads it on an empty deck or the first stopped deck if both are loaded.

![Deck screen showing the track list](img/modulr-deck-screen-tracks.png)

## rekordbox

Enable sync in **Settings > rekordbox** and close rekordbox. Playlists, track order, cues and genres sync both ways. Modulr backs up the library before each write.

- Deleting a playlist in either app deletes it in both.
- Tag edits in Modulr replace the track’s tags in rekordbox.
- Moving a track to the Trash in Modulr removes it and its cues from rekordbox.

## Sockseek

Enable Sockseek in **Settings > Seek** and sign in with a Soulseek account. Open **Sockseek** in the sidebar, search for `Artist - Title` and click **Get Best**.

**Best Only** shows lossless or 320 kbps tracks from users with a free slot. Turn it off to see all results.
