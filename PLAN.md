# PianoTutor plan

Personal piano-learning app for iPad mini and iPhone. Not for the App Store.
Last updated: 14 Dec 2026.

## Who it is for

- Acoustic piano, no MIDI. Level: beginner who reads a little.
- Wants Christmas songs and pop (Olivia Rodrigo).

## Status

| Milestone | State |
|---|---|
| 1. Import and display | Code written. Package tests pass (21). App target **not yet compiled or run**: waiting on the GitHub repo (CI) and a first Run in Xcode. |
| 2. Listening | Not started. See "Proposed change" below. |
| 3. Practice tools | Not started. |
| 4. Feedback | Not started. |
| 5. Library | Not started (a plain list of bundled pieces exists). |
| 6. Microphone mode | Not started. |

### What milestone 1 contains

- `Packages/PianoCore`: `Score` model (notes with pitch, onset, duration, hand, bar; bars; tempo map),
  MusicXML importer, MIDI importer, keyboard geometry. XCTest suite, runs on Linux and macOS.
- `App/PianoTutor`: library list, player screen with sheet music (top), falling notes, on-screen
  keyboard, play/pause, scrub, tempo 25–150 %, per-hand sound on/off.
- 19 bundled pieces (8 easy arrangements as MusicXML, 11 originals as MIDI).
- GitHub Actions workflow: package tests + simulator build on a macOS runner.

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

## Proposed change to the milestone order (needs your yes)

The brief assumed a MIDI keyboard first and the microphone last. With an acoustic piano that order
gives you nothing to test in milestones 2 to 5. Proposal:

- **Milestone 2 becomes microphone listening.** Not open-ended transcription: at each moment the app
  knows which notes the score wants, so it only has to decide whether those pitches are sounding.
  That is far more tractable than transcribing arbitrary chords, and it covers wait mode for
  two-hand pieces. Single notes first, then expected chords.
- CoreMIDI input (USB and Bluetooth, pairing screen) stays in the plan as a small side task, but I
  cannot verify it without a keyboard and neither can you. It moves to the end unless you get one.
- Risks to expect with a microphone: octave errors on low bass notes, the piano's own resonance
  holding earlier notes, room noise. Wait mode tolerates these better than timing scores do, so
  grading (milestone 4) should weight pitch over timing at first.

## Open questions

1. Confirm the milestone reorder above.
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

- My shell on the Mac is a Linux sandbox: it runs the package tests (Swift 6.4.3 for Linux) and
  Verovio in Node, but has no Xcode.
- Xcode can be clicked but not typed into, and I could not open the project from Finder in the
  background. So: you open `PianoTutor.xcodeproj` once; I can then press Run and read build errors.
- The Simulator app is not reachable through computer use at all, so I cannot see the running app.
  For what the app looks like, I depend on your screenshots or your description.
- CI on a macOS runner is therefore the main compile check. It needs the GitHub repo to exist.

## Not verified yet

- The app target has never been compiled. Expect a round or two of compile fixes on first build.
- Nothing has run in the Simulator or on a device.
- The easy arrangements were written by me from memory of public-domain tunes. They pass structural
  checks and engrave in Verovio, but nobody has listened to them. Wrong notes are possible.
