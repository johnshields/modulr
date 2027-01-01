# Modulr

Paths are relative to the repository root. The `justfile` lists build and packaging commands.

## Working conventions

- Related changes share one branch. After a merge, follow-up work starts from the latest `main`. Staged work and unrelated edits stay intact.
- Bug reports start with the observed symptom. Trace likely causes through the callers before editing, including every reader of a setting. Record the cause and the focused check in the pull request.
- Code, filenames and app strings use US spelling. Comments and documentation use UK English. Spelling changes preserve existing preference keys, database fields and names on disk.
- **Shared components.** Check the shared layout and existing controls first. Add a control used across screens once in their common layout. Pass in the state and actions that vary by screen.
- **Object-oriented design (OOP).** Give each type one clear responsibility. Keep state and the rules for changing it together. Views display state and forward actions to the model or service that owns it.
- **DRY.** Keep each rule in one place. Reuse or extend existing logic before adding a helper. Both `DeckPadStrip` and `MidiController` call `loopIn()` and `loopOut()` on `AudioPlayer`. Check all callers when changing shared behaviour.
- **Comments.** Default to clear names without comments or docstrings. Only explain details the code cannot convey, such as a MIDI byte or hardware quirk. Skip descriptions of how the UI looks. Design decisions belong in the pull request.

## App and audio

| Area | Where it lives |
| --- | --- |
| Native controls | `Modulr/Views/Shared` contains common layouts, settings and colours. |
| Library and playlists | `Modulr/Models` owns state and editing rules. `Modulr/Data` holds SQLite schemas and queries. |
| Decks and recording | `Modulr/Audio/Playback` handles playback, mixing and recording. `just dsp` regenerates the effects header from `ModulrDSP/beatfx.dsp`. |
| Controllers | `Modulr/Audio/Midi/DDJMap.swift` maps controls and LEDs. `MidiController.swift` applies those actions to the selected deck and mixer. |
| Analysis and tags | `scripts/analyze.py` dispatches commands to `scripts/modulr`. Swift sends arguments through `PythonRunner` and reads progress and results through `AnalyzeOutput`. |
| rekordbox and USB | `Modulr/Audio/Rekordbox` coordinates requests. `scripts/modulr/rekordbox` reads, backs up and writes libraries. |

Swift and Python share command flags, preferences and output formats. For example, `Modulr/Models/NamingSettings.swift` recognises the filenames that `scripts/modulr/metadata/naming.py` builds. Both need to agree on fresh installs and with saved preferences.

The track table and controller share the selection in `Library`. **Load** leaves a track cued by default. In mixer mode, a playing deck keeps its track. Holding **CUE** at the cue point previews the track. Releasing it returns to that point.

`Modulr/Models/CueStore.swift` keeps the deck’s **CUE** point local to each track. Hot cues and memory cues sync with rekordbox. Pending local edits survive a refresh until the write succeeds.

## Verification

A copied rekordbox database can still reference the original audio files. Genre sync in `scripts/modulr/rekordbox/writer.py` writes tags to those paths. Before running `sync()` on a copy, stub both `exists` and the tag writer.

| Change | Check |
| --- | --- |
| Mac app | `just build` checks compilation. UI checks use the current app packaged by `scripts/run.sh` with the SDK from `scripts/sdk.sh`. Compare the SDK and minimum macOS version separately with `xcrun vtool -show-build` on both the packaged and installed apps. |
| Python | Run the affected cases in `scripts/tests` with the interpreter that has the analysis dependencies. Fixtures and test doubles stay in the test suite. |
| Rename, sync or USB export | Work on copies. Read back paths, track order, cues and beat grids. For USB, check both device libraries. |
| Updater | `Modulr/UpdateController.swift` allows a restart only when both decks and the recorder are idle. Test playback, recording and idle separately. |

## Guide and screenshots

`assets/user-guide.md` pairs each action with its result. Warnings about replacements, deletions and sync come before the action.

Labels like **Analyze** and **Favorites** match the app. Bold marks controls, backticks mark filenames and tables pair shortcuts or pads with actions. Native accent colours vary, so descriptions use the control’s name and state.

Screenshots in `assets/img` show the packaged app with descriptive alt text and no personal details. Performance shots use different tracks from `glossy_rototom`, with playback, meters, FX and recording active at low volume. After capture, stop recording and playback and restore FX and display settings.

## Download page

Root `modulr.json` supplies the display name, descriptions and URLs. `just sync-config` updates the README, guide and Homebrew cask. Releases also sync the GitHub description.

In `assets/web`, `index.html` holds the markup, `style.css` sets the layout and blue link colour, and `app.js` renders the guide and gallery. Gallery order is **Single Deck**, **Mixer**, **Deck Screen**.

`just web` builds `.build/pages`. Local previews use a free port and stop after the check. Desktop and phone checks in Orca cover the guide anchor, contents links, images, table wrapping and horizontal scrolling. Reused filenames may need a hard refresh after deployment.

Modulr features are free. The optional **Buy Me a Coffee** link belongs in the download footer and Mac About panel.

## Releases

`scripts/release_notes.py` reads `## Release notes` from merged pull requests. Each bullet describes one visible change in plain English. The parser recognises `New:`, `Fixed:` and `Changed:` and flags lines over 90 characters.

`just release` switches to `main` and fast-forwards it. A resumed upload uses the original DMG for its tag. New code needs a new tag. `scripts/release.sh` updates the cask, README and download page together.

The Mac app can be signed ad hoc. Sparkle signs updates separately with the existing key in the Mac’s login Keychain. Any access prompt needs approval on that Mac, even during a remote release. The private key stays in Keychain.

Before publication, verify the DMG and appcast signatures. After deployment, check the live version, download without signing in and compare the SHA-256 with the cask.
