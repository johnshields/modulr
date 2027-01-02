# Modulr User Guide

Less admin, more mixing.\
An open-source DJ toolkit for Mac to tidy your library, check audio quality and record your sets.

![Modulr playing unlocked love from glossy_rototom with Echo and recording active](img/modulr_v1.0.35.png)

## Installation

Modulr runs on Apple silicon Macs with macOS 14 Sonoma or later. Open the DMG, drag **Modulr** into **Applications** and open it from there.

If macOS blocks a trusted download, go to **System Settings → Privacy & Security → [Open Anyway](https://support.apple.com/guide/mac-help/mh40617/mac)**.

If rekordbox is installed, [sync](#rekordbox) is on by default. **Library edits in Modulr also apply to rekordbox, including deletions.** If rekordbox is open, Modulr waits until you quit it.

Sockseek also starts enabled. Change either setting in **Modulr > Settings**. Updates keep these settings.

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
- [Artwork](#artwork)
- [Genres](#genres)
- [Convert to MP3](#convert-to-mp3)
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
- The **track table** lists the newest tracks first in folders and follows track numbers in playlists. Right-click its header to choose the columns.
- The search box sits above the table. The tabs beside it search the open list, every crate under **Crate** or Soulseek under **Sockseek**.
- The button at the right of that bar shows or hides the track info panel, with tags, file details and cues.
- The sun, moon and half-circle at the foot of the sidebar switch between light, dark and system appearance.

## Getting started

1. Click **+** beside **Crate** and choose a folder of MP3, M4A, AAC, WAV, AIFF or FLAC files.
2. Double-click a track to play it, or select it and press Return.

Right-click a crate and choose **Remove from Crates** to hide it. The folder and files stay on disk.

## Analyzing tracks

![Analyze menu](img/modulr-analyse.png)

In single-deck view, click the waveform and magnifying glass icon to open **Analyze**.

- Choose **Current Track** or **Whole Folder** to detect BPM and key.
- **Rename file after analyze** is on by default. For names like `lifetime (remix) [F, 127]`, set **Filename** and **Brackets** in **Settings > Analysis**.
- **Reset Names (clean)** removes the key and tempo from filenames.

When Modulr renames or moves a track, the next sync updates its file path in rekordbox.

In a crate, choose **Analyze > Un-analyzed** above the track list to show only tracks missing BPM or key. The filter clears when none remain.

## Harmonic mixing

While a track plays, the **Key** column shows compatible keys in bold green using the Camelot wheel.

## Per-track actions

![Track context menu](img/modulr-options.png)

Right-click a track to open its menu.

- **Edit Track Info…** opens the tag editor. For untagged tracks, the filename fills in the title. Sync sends changes to the title, artist, album, genre and year to rekordbox. Blank fields don’t overwrite existing values.
- Use **Re-analyze BPM/Key** or **Show Spectrum** to check a track.
- **Brighten Track…** and **Normalize Loudness…** change the audio. **Trim End Silence** removes trailing silence longer than ten seconds.
- Choose **Add to Playlist** or **Show in Finder** to organise files.
- After **Move to Trash**, the next sync removes the track and its cues from rekordbox and drops the track from every playlist.

## Artwork

Artwork changes save straight to the audio file. Right-click a track, choose **Edit Track Info…** and click **Find** under the cover. **Find Artwork** searches the iTunes catalogue by title and artist. Adjust either field and click **Search** to try again.

Click a cover to save it, choose **Replace…** for a JPEG or PNG on disk, or **Remove** to clear it. For new downloads, see [Sockseek](#sockseek).

## Genres

Genre changes are saved to the audio file. **Set Genre…** and **Tidy Genre** can replace existing tags in every playlist that uses the file.

- Select **No Genre**, then **Find Genres** to look up missing genres in the iTunes catalogue. For selected tracks, right-click and choose **Find Genre**. Modulr needs a matching artist and leaves existing genres intact.
- Right-click a track, a selection or a playlist and choose **Set Genre…**. Type a genre or pick a suggestion, then click **Set Genre**.
- Right-click tracks and choose **Tidy Genre** to keep the first specific genre in a list. It expands `DNB` to `Drum & Bass` and keeps recognised Beatport names such as `Techno (Peak Time / Driving)` together.

Sync fills missing genres in either direction. If the file and rekordbox already have different genres, use **Edit Track Info…** to change the genre in both.

## Convert to MP3

Right-click a track and choose **Convert to MP3…**. Click **Convert to MP3** to create a 320 kbps copy in the same folder. Modulr copies the tags and artwork it can read and won’t overwrite an existing MP3.

Click **Preview MP3** and check the cue message. If Modulr can’t match the audio, cues stay with the original. Choose **Keep Both** to keep them.

**Move Original to Trash** switches playlists and favourites to the MP3. If the audio matches, cues and the beat grid follow the MP3 in Modulr and in rekordbox at the next sync.

## Quality and the spectrum

![Spectrum view](img/modulr-spectrum.png)

The **Type** column estimates audio quality from the track’s high-frequency cut-off.

- **Crisp** indicates full bandwidth.
- **Punchy** suggests 320 kbps MP3 or high-quality AAC.
- **Muddy** suggests 192 to 256 kbps.
- **Cooked** suggests 128 kbps or less.

Choose **Show Spectrum** to see the spectrogram. Black marks silence and red marks the loudest sounds. The cut-off frequency appears below.

## Playlists and favorites

With sync on, changes to playlist names, folders, tracks and their order carry over to rekordbox and back. **Deleting a linked playlist in either app removes it from both.**

Click **+** beside **Playlists**. Drag tracks onto the new playlist or use **Add Tracks…** to select several from a crate or folder. Once a playlist has tracks, **Add Tracks…**, **Edit Order** and **Move…** sit under **Tracks** above the list.

- **Already in playlist** means the same file is there. Click **Show Existing** to select it.
- **Possible duplicate** means a different file looks like the same track. **Add Anyway** renames the incoming file on disk, for example to `Track (Edit) [F, 127].mp3`. Type a different label or clear the field to keep the filename. **Skip** leaves the file and playlist alone.
- Drag playlists and folders in the sidebar. Drop on the top or bottom half of a playlist to place an item before or after it. Drop on a folder to move it inside, or on **Playlists** to return it to the top level.
- Star a track to add it to **Favorites > Tracks**. Star a folder to pin it. Favourites and recents stay in Modulr.
- In **Tracks > Edit Order > Sort**, choose **Key** to follow the Camelot wheel. **BPM up, keys matched** and **BPM down, keys matched** group compatible keys as the tempo rises or falls.
- **Move…** gathers the playlist’s files in one folder. **Re-analyze…** backs up filenames before checking BPM and key again.

Right-click a track and choose **Find Clean Version…** to search Soulseek for a lossless or 320 kbps copy. Modulr warns if only different lengths are available. Compare both tracks, then choose **Replace**. Cues, beat grids and playlists carry over. Select **Keep tags** to copy tags and artwork too.

## Edit menu

Click the track table first. In a search box, the same shortcuts edit text.

| Command | Shortcut | Effect |
| --- | --- | --- |
| Select All | ⌘A | Select all visible rows. |
| Copy | ⌘C | Copy file references in display order. |
| Cut | ⌘X | Copy tracks and remove them from the playlist. Files stay on disk. |
| Paste | ⌘V | Add audio files to the open playlist and review duplicates. |
| Undo | ⌘Z | Reverse a playlist, playlist folder, cue or beat grid edit. |
| Redo | ⇧⌘Z | Reapply the edit. |

**Cut** and **Paste** work only in local playlists. The next sync updates the matching playlist in rekordbox. Cutting a track leaves it in the rekordbox collection. For USB tracks, use **Import to Crate**.

**Undo** restores playlist tracks and their order. For **Add Anyway**, it also restores the incoming filename. Other file moves and tag edits can’t be undone.

## USB drives

Library sync updates rekordbox on your Mac. To update a USB drive, export the playlist again.

Expand a drive under **USB** to browse its playlists. Click **+** beside the drive to import, export or eject.

- Right-click selected tracks in a USB playlist and choose **Import to Crate**. Pick a crate or **Choose Folder…**.
- For a whole playlist, right-click its name and pick a destination under **Import to Crate**. The audio goes into the crate and the playlist appears under **Playlists**.
- For the whole drive, choose **+ > Import All** and pick a destination. The counter beside the drive shows progress.

Modulr reuses matching tracks and imports cues, saved loops and beat grids. Local cues and grid edits take priority.

Right-click a playlist or folder and choose **Export to USB**. To export everything in sidebar order, choose **+ > Export All** beside the drive or **+ > Export All to USB** beside **Playlists**.

The first export sets up a blank FAT32, exFAT or Mac-formatted drive. If rekordbox is open, choose **Quit rekordbox and Export** to update both device libraries. Modulr reopens rekordbox in the background afterwards. Exporting again can fix blank previews and skips unchanged analysis files.

**Remove from USB** in the playlist’s right-click menu removes only the playlist. Once transfers finish, choose **+ > Eject**.

## DJ System

![DJ System showing the Player profile and USB export controls](img/modulr-dj-system.png)

To review a profile before applying it, turn off **Apply supported settings to Modulr on import** in **Settings > DJ System > Device**.

1. Choose **+ > Import DJ System…** beside a rekordbox USB. Modulr saves the profile on the Mac under the drive name.
2. In **DJ System > My Settings**, select the profile and edit **Player** or **Mixer**. Profiles save on your Mac and don’t sync automatically.
3. At the foot of any DJ System page, choose **Apply to Modulr**, **Apply to rekordbox…** or **Export to USB**. Check the destination before confirming. Only **Player** and **Mixer** settings go to USB.

**General** sets the column beside track titles. **Browse** sets the order of **Category** and **Sort**. Both choices stay on the Mac. Find backups under **Device > Show USB Backups**.

## Decks and mixer

![Mixer view](img/modulr-mixer.png)

- Choose **View > Mixer** or click the sliders beside **Record** to show both decks.
- Drag a track onto a waveform in either view. In the mixer, stop the deck first. You can also right-click a track and choose **Load on Deck A** or **Load on Deck B**.
- Drag knobs up or down. Double-click to reset. Hover over a shortened tempo label to see the full value.
- In **Settings > Mixer**, choose a **Recording format** (WAV, AIFF, FLAC, M4A or MP3) and a **Recordings folder**.
- Click **Record** or press ⇧⌘R to start or stop recording the master mix. Find the recording under **Recordings > All Mixes**.
- If a saved recording starts or ends with silence, Modulr offers to trim it. **Keep Original** leaves the file as it is. Turn the prompt off in **Settings > Mixer**.

When you’re not typing, **Space** plays or pauses Deck A. The number keys **1** to **8** set or trigger its hot cues **A** to **H**. Hold **Shift** and press the same key to clear a cue.

## Cues, loops and jumps

Hot cues, memory cues and saved loops sync with rekordbox. The deck’s **CUE** point stays in Modulr.

- Click a pad from **A** to **H** to set or play a hot cue. Shift-click to clear it.
- Hold **CUE** to play from the cue point. Release to return. On a stopped deck, pressing **CUE** elsewhere sets a new point. Shift-click to return to the start.
- **MEMORY** saves a cue. Use the arrows to jump between cues on a stopped deck. Enable jumps during playback in Settings.
- Click **IN** to mark the start. The orange highlight follows the playhead until you click **OUT** to start looping. **CANCEL** clears the start.
- While looping, click **IN** or **OUT** to move that end to the playhead. **EXIT** leaves the loop. **RELOOP** jumps back to it.
- **4**, **8** and **16** set the loop length in beats. Click the lit pad again to exit.
- **Quantize** snaps new cues and loop ends to the nearest beat.

In a narrow window, hover over the icon beside **16** to see whether it cancels, exits or resumes the loop.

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
- Grid edits sync once rekordbox has analysed the track. For a single-tempo grid, the BPM updates too.

## Controller

On a Pioneer DDJ-FLX4 or DDJ-800, **SHIFT** + **CUE** returns to the start of the track. **Settings > Decks > Jog adjust** controls how much the jog wheel bends the tempo.

- Press **IN** and **OUT** to [set a loop](#cues-loops-and-jumps). Press **SHIFT** + **IN** or **SHIFT** + **OUT**, then turn the jog wheel to fine-tune that end. Press the same combination again to finish.
- The **CUE/LOOP CALL** arrows halve or double a loop. Outside a loop, they jump between memory cues. Hold **SHIFT** and press an arrow to jump by the selected number of beats.
- **RELOOP/EXIT** cancels a pending start, exits a loop or returns to the last loop. **SHIFT** + **RELOOP/EXIT** pauses at its start.
- Hold **SHIFT** + **PLAY** to play backwards. Release to resume where the track would have reached.
- **SHIFT** + **SYNC** cycles through tempo ranges. **SHIFT** + headphone **CUE** toggles Quantize. **SHIFT** + a hot cue pad clears that cue.

On the DDJ-FLX4, **SHIFT** + **SMART FADER** toggles Deck Screen and **SHIFT** + **SMART CFX** starts or stops recording. Press the browse knob to switch between decks and tracks. **SHIFT** + the browse knob opens crates and playlists.

Hold the browse knob for a second to enter or leave grid adjustment. In this mode, turn the ring to shift the grid or the top to adjust BPM. **CUE** sets a beat at the cue point. **SHIFT** + **CUE** resets the grid.

## Deck screens

![Deck screen](img/modulr-deck-screen.png)

Choose a display in **Settings > Screens**, then **View > Show Deck Screen** (⇧⌘D). The display stays awake by default.

With a touchscreen monitor plugged in, tap, drag and swipe on Deck Screen as you would with a mouse. While Modulr is open, its touches act on Deck Screen only. Tap a track to pick it and tap it again to load it. A touch switches single deck to mixer view. The first time, Modulr asks for Input Monitoring. Turn touch off with **Touchscreen controls Deck Screen** in **Settings > Screens**.

- Press ⇧⌘L to switch between decks and the track list, or ⇧⌘B to browse crates and playlists.
- Use **↑** and **↓** to select a crate, playlist or track. **→** or **Return** opens a crate or playlist. **←** goes back.
- Press **Return** on a track to load it on an empty deck or the first stopped deck if both are loaded. **Esc** closes Deck Screen on that display.

![Deck screen showing the track list](img/modulr-deck-screen-tracks.png)

## rekordbox

In **Settings > rekordbox**, turn on **Sync playlists, renamed files and converted cues**. Modulr applies pending edits when you enable sync. Leave Modulr running and quit rekordbox to let it sync automatically.

- Check the sync status in **Settings > rekordbox** or choose **Sync Now** with rekordbox closed.
- To sync from a playlist, click **rekordbox** above the track list. If Modulr asks to quit rekordbox for a sync, USB export or DJ System update, it reopens it in the background afterwards. If rekordbox was closed, it stays closed.
- See [Genres](#genres) for how sync handles missing and conflicting tags.
- Modulr backs up the library before writing to it. Choose **Show Backups** in **Settings > rekordbox** to find a copy.

## Sockseek

Open **Sockseek** beside the search box above the track list. If it’s hidden, enable it in **Settings > Seek**. Choose a download folder, click the account icon, enter your Soulseek username and password and click **Save**. **Forget** removes the account and its saved password.

Search for `Artist - Title` and click **Get Best** to download a match from Soulseek.

**Best Only** shows lossless or 320 kbps tracks from users with a free slot. Turn it off to see all results.

For a Spotify playlist, click **Bulk…**. The first time, enter the **Client ID** and **Client Secret** from a Spotify developer app owned by a Premium account and click **Save**.

Paste a public playlist link and click **Add Tracks**. Review the list, choose a destination under **Add to Playlist** and click **Get** beside the track count. Spotify supplies the list. Sockseek searches Soulseek for the audio. For private or Spotify-curated playlists, use **Import…** with a CSV or text file instead.

Open the sliders menu in **Sockseek**. Under **After Download**, choose what Modulr writes to each new file.

- **Analyze BPM + Key** saves the tempo and key as tags.
- With analysis on, **Rename to DJ Format** renames the file and updates the title and artist tags using **Settings > Analysis**. Modulr can pick up a missing artist from an `Artist - Title` filename.
- **Find Artwork** keeps existing covers and saves the first iTunes match for missing artwork. It also looks up a missing [genre](#genres) or tidies the existing one.

Modulr skips formats it can’t tag, including FLAC. To tag a copy, [convert it to MP3](#convert-to-mp3). Use **Edit Track Info…** to check the result or fill in the album and year.
