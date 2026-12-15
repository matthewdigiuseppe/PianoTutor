# PianoTutor

A personal piano-learning app for iPad and iPhone: sheet music, falling notes over a keyboard, and
playback at any tempo. Native Swift and SwiftUI. No accounts, no analytics, no network at run time.

See `PLAN.md` for status, decisions and open questions.

## Layout

```
Packages/PianoCore/     Swift package: music model, MusicXML and MIDI importers, unit tests
App/PianoTutor/Sources/ SwiftUI app
App/PianoTutor/Web/     sheet.html + Verovio (LGPL-3.0) for engraving
App/PianoTutor/Scores/  bundled pieces, generated.json and external.json (title, source, licence)
scripts/                make_arrangements.py writes the easy arrangements; make_icon.py draws the icon
docs/SONGS.md           links for pieces you download yourself
```

## Run in the Simulator

1. Open `PianoTutor.xcodeproj` in Xcode 16 or newer.
2. Pick an iPad mini or iPhone simulator in the toolbar.
3. Press Run (Cmd-R).

## Install on your iPad or iPhone

This needs your Apple account; a free one works.

1. Xcode > Settings > Accounts: add your Apple ID.
2. Select the project in the navigator > target **PianoTutor** > Signing & Capabilities. Tick
   "Automatically manage signing" and choose your Personal Team. If Xcode says the bundle
   identifier is taken, change `com.digiuseppe.PianoTutor` to something unique.
3. Connect the device by cable and unlock it. On the device: Settings > Privacy & Security >
   Developer Mode > on (the device restarts).
4. Choose the device in Xcode's toolbar and press Run.
5. First launch only, on the device: Settings > General > VPN & Device Management > trust your
   developer certificate.

With a free Apple account the app stops opening after 7 days; press Run again to renew. A paid
developer membership extends that to a year.

## Tests

```
swift test -c release -Xswiftc -enable-testing --package-path Packages/PianoCore
```

The suite also loads every file in `App/PianoTutor/Scores`. GitHub Actions runs the tests and a
simulator build on every push.

## Bundled music

Every file has an entry with source and licence in `generated.json` or `external.json`.

- Easy arrangements (MusicXML): written for this project, CC0. Regenerate with
  `python3 scripts/make_arrangements.py`.
- Originals (MIDI): Mutopia Project editions, CC0. Each entry links its Mutopia page and LilyPond source.

## Licences of bundled software

- Verovio 6.4.1, LGPL-3.0, unmodified. See `App/PianoTutor/Web/VEROVIO-NOTICE.txt`.
