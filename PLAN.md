# PianoTutor plan

Personal piano-learning app for iPad mini and iPhone. Not for the App Store.
Last updated: 15 Dec 2026 (milestone 2).

## Who it is for

- Two users: a 12-year-old and her dad. The design is aimed at her; a plain look stays available.
- Acoustic piano, no MIDI. Level: beginner who reads a little.
- Wants Christmas songs and pop (Olivia Rodrigo).

## Status

| Milestone | State |
|---|---|
| 1. Import and display | Built and run in CI (Xcode 26.6): tests pass, app builds, launches and plays on iPad mini and iPhone 17 Pro simulators. **Waiting for your test on the iPad.** |
| 2. Listening (microphone) | Built 15 Dec 2026: My turn mode waits for your notes; sound check screen. Passes on synthetic audio and runs in the simulators. **Never tested with a real piano.** |
| 3. Practice tools | Not started. |
| 4. Feedback | Not started. |
| 5. Library | Not started (a plain list of bundled pieces exists). |
| 6. Microphone mode | Not started. |

### What milestone 1 contains

- `Packages/PianoCore`: `Score` model (notes with pitch, onset, duration, hand, bar; bars; tempo map),
  MusicXML importer, MIDI importer, keyboard geometry, and from milestone 2 the pitch analyser and
  wait tracker. XCTest suite (37 tests), runs on Linux and macOS.
- `App/PianoTutor`: library list, player screen with sheet music (top), falling notes, on-screen
  keyboard, play/pause, scrub, tempo 25–150 %, per-hand sound on/off.
- 19 bundled pieces (8 easy arrangements as MusicXML, 11 originals as MIDI).
- GitHub Actions workflow: package tests + simulator build on a macOS runner.

## Design (added 14 Dec 2026)

Brief: nicer for a 12-year-old, small friendly touches rather than a kids' app.

- **Three looks**, switched from the palette button in the library and remembered on the device:
  Soft pastel (default), Bright and bold, Classic. All colours live in `Theme.swift`.
- **Library**: song cards with a picture (an emoji from the manifest), grouped as Christmas songs,
  Easy to start, A bit harder, For later. Levels are words (Starter, Easy, Medium, Hard, Very hard).
  Short titles on cards; full title, licence and source are on the "About this music" sheet (the
  info button on the practice screen).
- **Controls**: one big play button, Slower and Faster buttons in fixed steps (40 % to 130 %)
  instead of a tempo slider, and a Both hands / Right hand / Left hand switch. The hand that is
  switched off is silent and drawn faintly.
- **Small touches**: a card with a star when the piece reaches the end, and a star on that song in
  the library. For now the star only means "played through to the end"; once listening exists it
  should mean she played it.
- **App icon**: drawn by `scripts/make_icon.py`.
- **Name**: still PianoTutor. Changing it is one build setting (`INFOPLIST_KEY_CFBundleDisplayName`)
  plus the title in `LibraryView.swift`.

## Decisions

1. **Notation: Verovio 6.4.1, WebAssembly build, inside a WKWebView.** Licence LGPL-3.0, bundled
   unmodified as one JS file, no network at run time. Chosen over a native C++ build of Verovio
   because the JS build needs no compiler toolchain work, and I could test it here in Node against
   every bundled score. Its timemap gives note ids per quarter-note position, which drives the
   highlight during playback. OpenSheetMusicDisplay (BSD-3) was the alternative; Verovio engraves
   better and its timemap is simpler to sync. No mature native Swift MusicXML renderer exists.
2. **Audio: AVAudioEngine + AVAudioUnitSampler, no AudioKit.** AudioKit (MIT) would add a dependency
   for things AVFoundation already does. For the microphone work, AudioKit's pitch tap is
   single-note only; the plan there is our own FFT with Accelerate, checking for the notes the score
   expects (see milestone 2).
3. **Timing unit is the quarter-note beat**, not seconds. Tempo changes then never touch note data,
   and positions match Verovio's `qstamp` directly.
4. **Hands**: MusicXML staff 1 = right, staff 2 = left. MIDI: track names if they say so, otherwise
   the higher-pitched track is the right hand; a single track splits at middle C.
5. **Xcode project is hand-written** (`objectVersion 77`, synchronized source folder), because no Mac
   toolchain was reachable while writing it. Needs Xcode 16 or newer.
6. **Deployment target iOS 17** (uses the Observation framework). Bundle id `com.digiuseppe.PianoTutor`.
7. **Repeats are not expanded** yet in MusicXML; pieces play straight through as written.

## Milestone order (agreed 15 Dec 2026)

Microphone listening moved up to milestone 2 because the piano is acoustic. CoreMIDI input (USB and
Bluetooth, pairing screen) moves to the end; it cannot be tested without a MIDI keyboard.

## Milestone 2: how listening works

- **My turn** (switch above the controls): the app is silent, the notes fall, and the playhead
  stops at each note until the microphone hears it. A Skip button gets past a note it will not
  hear. The hand switch decides which hand is expected. Keys the microphone hears get a yellow dot.
- **Sound check** (microphone button in the library): shows which keys the app hears, with no song.
- **The star** now means she played the song through in My turn. Listening to the app play it ends
  with an invitation to try, and no star.
- **Method**: not free transcription. Every 23 ms the app takes the last 93 ms of sound, finds the
  spectral peaks, and asks of each expected key whether its overtone series is there
  (`PitchAnalyzer`). `WaitTracker` then applies the rules: every expected note must be heard in two
  slices in a row; a note used for one step must be struck again before it counts for the next; a
  note is refused when a lower, unexpected note explains it better; extra notes are ignored; playing
  up to three quarters of a beat early counts. All of this is in PianoCore, with tests.
- Nothing is recorded or stored.

### What the tests show (synthetic piano, not a real one)

The test suite synthesises a piano-like sound (decaying, slightly stiff overtones, hammer noise,
dampers, hiss) and plays it to the same code the app uses.

- Single notes G2 to E6 are each identified, also with the piano 18 cents sharp or flat.
- Six arrangements, first 24 beats, played correctly: all 119 steps followed, the playhead held
  back about 30 ms per step.
- 73 wrong notes (each note of the first ten beats replaced by its upper neighbour): 70 blocked.
  The 3 that passed are the known weak spot below.

### Known limits

- **Octaves in both hands.** When the left hand plays C3 and the right hand C4 together, C4 has no
  overtone that C3 does not also produce, so a wrong right-hand key can pass there.
- **Bass.** Below about C3 neighbouring keys are closer together than the analysis resolves well,
  and below C2 it does not try.
- **Sustain pedal.** A re-struck note is recognised by its sound dying away and coming back. With
  the pedal down that is weaker, so fast repeated notes may need Skip.
- **The app's own sound.** My turn is silent on purpose; the microphone would hear the speaker.
- **Untested in reality**: a real piano's overtones, the room, the iPad's microphone, distance and
  background noise. The thresholds are first guesses and will need tuning from real use.

## Open questions

1. Does My turn follow a real piano? Use Sound check first and report which keys it gets wrong.
2. Piano sound. Playback currently uses the sampler's built-in tone, which is a plain beep. A real
   piano needs a sound font. Candidate from memory, not yet checked: FreePats "Upright Piano KW" (CC0).
   Say yes and I will verify its licence and size, then add it.
3. Pop songs cost money to get legally in an importable format; see `docs/SONGS.md`.
4. The originals are MIDI only, so they have falling notes but no sheet music. MusicXML versions
   exist on MuseScore (free account); links in `docs/SONGS.md`.
5. The repository lives inside Dropbox. Git and Dropbox can conflict if two machines touch `.git` at
   once. Fine for one Mac; worth moving out of Dropbox if that changes.
6. GitHub Actions on a private repo: macOS minutes count 10x against the free 2,000 a month, so
   about 200 macOS minutes. A run is a few minutes. No charge unless you raise the spending limit.

## How verification works in practice

- My shell on the Mac is a Linux sandbox: it runs the package tests (Swift for Linux) and Verovio
  in Node, but has no Xcode. Xcode on the Mac can be clicked but not typed into, and the Simulator
  window is not reachable, so local runs are yours.
- CI is the real check. On every push the macOS runner runs the unit tests, builds the app, boots
  an iPad mini and an iPhone simulator, launches the app with test switches (`-openPiece <id>
  -autoplay [-mute]`), and uploads screenshots plus a timing trace as the `simulator-screens`
  artifact. I read those.
- The GitHub repo was created **public**. Nothing private is in it, and public repos get free
  macOS minutes, but the brief said private. Switch it in Settings > General > Danger Zone if you
  want; macOS minutes then count 10x against the free 2,000 a month.

## Verified in CI (run of 14 Dec 2026)

- 21 unit tests pass on macOS and Linux, including a load of all 19 bundled files.
- The app builds with Xcode 26.6 and runs on iPad mini (A17 Pro) and iPhone 17 Pro simulators.
- Screenshots show the library, sheet music with the current notes highlighted, falling notes,
  lit keys and the controls, for MusicXML and MIDI pieces, in all three looks, plus the finish card
  and the star it leaves in the library.
- The timing trace matches the score tempo: 100, 72 and 120 BPM pieces advance 1.67, 1.20 and
  2.00 beats per second.

## Verified on the Mac (15 Dec 2026)

Built and run from Xcode as "My Mac (Designed for iPad)", signed with the Personal Team. Operated by
hand: opening a song, Play and Pause, Slower and Faster, the hand switch (the other hand fades),
the Both / Notes / Sheet switch, Back, and changing the look. All worked.

Xcode wrote the team id into `project.pbxproj` on the Mac. That change is local and not committed,
because the repository is public.

## Not verified yet

- **Sound.** The app did not crash with audio on, but nobody has confirmed hearing it.
- **Touch on a real iPad.** Scrubbing, rotation and finger-sized targets.
- **A real device.** The Mac and simulators so far.
- The easy arrangements were written by me from memory of public-domain tunes. They pass structural
  checks and engrave correctly, but nobody has listened to them. Wrong notes are possible.

## Known cosmetic issues

- On iPhone the song title is pushed out of the navigation bar by the view switch.
- Pieces with a wide range (Für Elise) get very narrow keys in portrait.
