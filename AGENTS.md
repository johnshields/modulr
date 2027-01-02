# Modulr

Paths are relative to the repository root. The `justfile` lists build and packaging commands.

## Working conventions

- Related changes share one branch. After a merge, follow-up work starts from the latest `main`. Staged work and unrelated edits stay intact.
- Every change lands through a branch and a pull request. Branch names are `<commit-type>/<short-slug>`. A pull request body has `## Changes`, `## Release notes` and `## Testing`. Housekeeping leaves the release notes empty.
- Mixxx is the reference for how a DJ feature behaves. Its code is not copied.
- The app and repository are named Modulr, with no earlier name in use.
- Sockseek is the Soulseek command-line tool Modulr downloads with. Each run logs in, so Modulr runs one job at a time.
- `just install` runs `scripts/setup.sh`, which asks nothing and never uses `sudo`. rekordbox and Sockseek options live in Settings.
- The [modulr roadmap](https://github.com/users/johnshields/projects/11) tracks work as `MDR` items with a status, priority and area.
- Bug reports start with the observed symptom. Trace likely causes through the callers before editing, including every reader of a setting. Record the cause and the focused check in the pull request.
- Code, filenames and app strings use US spelling. Comments and documentation use UK English. Database tables and columns use US spelling too. Spelling changes preserve existing preference keys and names on disk.
- **Shared components.** Check the shared layout and existing controls first. Add a control used across screens once in their common layout. Pass in the state and actions that vary by screen.
- **Object-oriented design (OOP).** Give each type one clear responsibility. Keep state and the rules for changing it together. Views display state and forward actions to the model or service that owns it.
- **DRY.** Keep each rule in one place. Reuse or extend existing logic before adding a helper. Both `DeckPadStrip` and `MidiController` call `loopIn()` and `loopOut()` on `AudioPlayer`. Check all callers when changing shared behaviour.
- **Comments.** Default to clear names without comments or docstrings. Only explain details the code cannot convey, such as a MIDI byte or hardware quirk. Skip descriptions of how the UI looks. Design decisions belong in the pull request.

## App and audio

| Area | Where it lives |
| --- | --- |
| Native controls | `app/Views/Shared` contains common layouts, settings and colours. |
| Library and playlists | `app/Models` owns state and editing rules. `app/Data` holds the SQLite queries and runs the migrations. `api/src/db` holds the schema, upgrade and migration SQL and the database diagram. |
| Decks and recording | `app/Audio/Playback` handles playback, mixing and recording. `just dsp` regenerates the effects header from `ModulrDSP/beatfx.dsp`. |
| Controllers | `app/Audio/Midi/DDJMap.swift` maps controls and LEDs. `MidiController.swift` applies those actions to the selected deck and mixer. |
| Analysis and tags | `api/src/main.py` dispatches commands to the packages beside it in `api/src`. Swift sends arguments through `PythonRunner` and reads progress and results through `AnalyzeOutput`. |
| rekordbox and USB | `app/Audio/Rekordbox` coordinates requests. `api/src/rekordbox` reads, backs up and writes libraries. |

Swift and Python share command flags, preferences and output formats. For example, `app/Models/NamingSettings.swift` recognises the filenames that `api/src/metadata/naming.py` builds. Both need to agree on fresh installs and with saved preferences.

Every table has a `uid`. Each table has one file in `api/src/db/schemas`, and the app bundle carries `api/src`. A change to an existing table is a numbered step in `app/Data/Migrations.swift` with its SQL in `api/src/db/migrations`. It runs once on the first launch after an update and saves a copy of the library first. Every schema change comes with `just db-diagram`, which redraws `api/src/db/database.svg` from the schema files. The Python tests fail while the diagram is out of date.

The track table and controller share the selection in `Library`. **Load** leaves a track cued by default. In mixer mode, a playing deck keeps its track. Holding **CUE** at the cue point previews the track. Releasing it returns to that point.

`app/Models/CueStore.swift` keeps the deck’s **CUE** point local to each track. Hot cues and memory cues sync with rekordbox. Pending local edits survive a refresh until the write succeeds.

A rekordbox USB behaves as it does on a CDJ in mixer view and deck view: playlists, folders, BPM, key, cues and beat grid on load.

Beat grid edits follow Mixxx: shift, set a beat, fine BPM steps, halve, double and reset. A BPM edit flattens a variable-tempo grid to one tempo. A track with no grid gets one from a set beat and its analysed BPM. Edited grids are written back to rekordbox. Edits to a USB track are saved in Modulr only and the drive is left unwritten.

## Interface

The main window is mixer view. Deck view means the Deck Screen windows. A change scoped to one leaves the other alone.

- Mixer view text is never cut short with an ellipsis.
- A note under a Settings control fits on one line, about 80 characters.
- Icon-only controls are named with `.help`. The sidebar toggle in the title bar has none.
- Menus use `MenuTitle`, `MenuButton` and `MenuToggle` from `MenuItems.swift`. The icon sits left of the title and a toggle's tick sits right.
- Name prompts use `NameSheet`.
- A click area in a spec is a click in the stated place. A touch counts as a click.
- An external touchscreen monitor acts on Deck Screen only, with taps, drags and swipes to scroll. `TouchPanels` takes the panel from macOS while Modulr runs, whatever its make, and needs Input Monitoring. Any touch switches single deck to mixer view. A Mac's built-in touchscreen is left to macOS.
- `SlideSwitch` and `ChoiceSwitch` are for deck and mixer controls. Other settings and sheets keep system toggles, checkboxes and menus.
- Stacked waveform rows are never taller than the deck waves above them. The 1280x480 bar screen sets the proportions.
- Single deck shares mixer view behaviour. It keeps its own default waveform zoom and its own transport row with AutoPlay and Shuffle.

## Verification

A copied rekordbox database can still reference the original audio files. Genre sync in `api/src/rekordbox/writer.py` writes tags to those paths. Before running `sync()` on a copy, stub both `exists` and the tag writer.

| Change | Check |
| --- | --- |
| Mac app | `just build` checks compilation. UI checks use the current app packaged by `scripts/run.sh` with the SDK from `scripts/sdk.sh`. Compare the SDK and minimum macOS version separately with `xcrun vtool -show-build` on both the packaged and installed apps. |
| Python | Run the affected cases in `api/src/__tests__` with the interpreter that has the analysis dependencies. Fixtures and test doubles stay in the test suite. |
| Rename, sync or USB export | Work on copies. Read back paths, track order, cues and beat grids. For USB, check both device libraries. |
| USB drive | A drive Modulr writes must read the same in rekordbox and on a CDJ: playlists, folders, order, analysis, cues and artwork. Writes to a real DJ drive wait for its owner's go-ahead, with Modulr and rekordbox closed. |
| Sockseek | Fixtures and test doubles. A live login with a real Soulseek account signs out that account's other session. |
| Install | The real `just install` path, including a root-owned `/usr/local/bin` and a build of every Python package. |
| Updater | `app/UpdateController.swift` allows a restart only when both decks and the recorder are idle. Test playback, recording and idle separately. An update test needs an installed release older than the latest tag. A local build is stamped with the latest tag and finds nothing to install. |

## Guide and screenshots

`assets/user-guide.md` pairs each action with its result. Warnings about replacements, deletions and sync come before the action. The guide and README stay minimal and plain, with no HTML and no em-dashes.

Labels like **Analyze** and **Favorites** match the app. Bold marks controls, backticks mark filenames and tables pair shortcuts or pads with actions. Native accent colours vary, so descriptions use the control’s name and state.

Screenshots in `assets/img` show the packaged app with descriptive alt text and no personal details. They are taken in a second copy opened from `.build/Modulr.app`, and the copy in the Dock is left as it is. Performance shots use different tracks from `glossy_rototom`, with playback, meters, FX and recording active at low volume. After capture, stop recording and playback and restore FX and display settings.

Each performance shot shows:

- Modulr in macOS full screen, with `glossy_rototom` in the track list.
- Both decks playing from a random point, away from the start and the end. Beat jump moves a freshly loaded track off 00:00.
- Tempo synced decks with beats aligned.
- Two tracks with different artists, artwork, adjacent keys and a BPM between 120 and 145. Both are synced to rekordbox and labelled **PUNCHY** or **CRISP**.
- Tracks and artists that differ from the other shots and from earlier published ones.
- Mixer knobs visibly turned, one deck's **LOW** all the way down and one headphone **CUE** on.
- **Record** and Beat FX lit, with the FX depth low.
- Every hot cue set on one deck and at least three on the other. Hot cues added for a shot come off afterwards, in Modulr and in rekordbox.

## Download page

Root `modulr.json` supplies the display name, descriptions and URLs. `just sync-config` updates the README, guide and Homebrew cask. Releases also sync the GitHub description.

In `assets/web`, `index.html` holds the markup, `style.css` sets the layout and blue link colour, and `app.js` renders the guide and gallery. Gallery order is **Single Deck**, **Mixer**, **Deck Screen**.

`just web` builds `.build/pages`. Local previews use a free port and stop after the check. Desktop and phone checks in Orca cover the guide anchor, contents links, images, table wrapping and horizontal scrolling. Reused filenames may need a hard refresh after deployment.

Modulr features are free. The optional **Buy Me a Coffee** link belongs in the download page links and Mac About panel.

## Releases

`scripts/release_notes.py` reads `## Release notes` from merged pull requests. Each bullet describes one visible change in plain English. The parser recognises `New:`, `Fixed:` and `Changed:` and flags lines over 90 characters.

A release with no visible changes still carries a note. One of its pull requests has a `Changed:` bullet in this form: `Housekeeping release: library and update tooling tidied, nothing changes in use.`

`just release` switches to `main` and fast-forwards it. A resumed upload uses the original DMG for its tag. New code needs a new tag. `scripts/release.sh` updates the cask, README and download page together.

The Mac app can be signed ad hoc. Sparkle signs updates separately with the existing key. `just release` uploads the DMG to a draft, then the `sign-release` workflow builds and signs the update feed with `scripts/appcast.py` and the `SPARKLE_PRIVATE_KEY` secret. Its tests hold the feed to the bytes Sparkle's own tool produced. The release is published once the signed feed is attached.

The workflow verifies the feed signature before attaching it. After deployment, check the live version, download without signing in and compare the SHA-256 with the cask.
