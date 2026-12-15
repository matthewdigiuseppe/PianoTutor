import XCTest
@testable import PianoCore

/// A rough stand-in for a recorded piano: decaying, slightly inharmonic partials, a noisy attack,
/// dampers on release and background hiss. Good enough to exercise the logic; it is not a real piano
/// in a real room, and passing these tests does not prove the app hears one.
struct SyntheticPiano {
    struct Stroke {
        var pitch: Int
        var start: Double   // seconds
        var length: Double  // seconds the key is held
        var loudness: Float = 0.2
    }

    var sampleRate = 44_100.0
    var noise: Float = 0.0015
    /// Whole-instrument tuning offset; home pianos are rarely exactly at A = 440 Hz.
    var detuneCents = 0.0
    private var seed: UInt64 = 0x9E3779B97F4A7C15

    private mutating func random() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(Int64(bitPattern: seed >> 11) % 2_000_001) / 1_000_000.0 - 1.0
    }

    mutating func render(_ strokes: [Stroke], seconds: Double) -> [Float] {
        let count = Int(seconds * sampleRate)
        var out = [Float](repeating: 0, count: count)
        for stroke in strokes {
            let f0 = 440.0 * pow(2.0, (Double(stroke.pitch - 69) + detuneCents / 100.0) / 12.0)
            let stiffness = 0.00015 * pow(2.0, Double(stroke.pitch - 60) / 14.0)
            let ring = stroke.pitch < 60 ? 1.6 : 1.0
            let first = Int(stroke.start * sampleRate)
            let last = min(count, Int((stroke.start + stroke.length + 0.25) * sampleRate))
            guard first < last else { continue }
            for h in 1...10 {
                let frequency = Double(h) * f0 * (1.0 + stiffness * Double(h * h)).squareRoot()
                if frequency > sampleRate * 0.45 { break }
                var amplitude = Double(stroke.loudness) * exp(-0.4 * Double(h - 1))
                if h == 1 && stroke.pitch < 48 { amplitude *= 0.35 } // weak fundamental in the bass
                if h == 2 { amplitude *= 1.15 }
                let decay = ring / (1.0 + 0.35 * Double(h - 1))
                let phaseStep = 2.0 * Double.pi * frequency / sampleRate
                var phase = Double(h) * 0.7
                for i in first..<last {
                    let t = Double(i - first) / sampleRate
                    var envelope = min(t / 0.004, 1.0) * exp(-t / decay)
                    if t > stroke.length { envelope *= exp(-(t - stroke.length) / 0.04) } // damper
                    out[i] += Float(amplitude * envelope * sin(phase))
                    phase += phaseStep
                }
            }
            // Hammer noise.
            let knock = min(last, first + Int(0.015 * sampleRate))
            for i in first..<knock {
                out[i] += random() * stroke.loudness * 0.3 * Float(1.0 - Double(i - first) / Double(knock - first))
            }
        }
        for i in 0..<count { out[i] += random() * noise }
        return out
    }
}

final class PitchAnalyzerTests: XCTestCase {

    private func frame(playing pitches: [Int], at time: Double = 0.2, noise: Float = 0.0015) -> PitchFrame {
        var piano = SyntheticPiano()
        piano.noise = noise
        let audio = piano.render(pitches.map { SyntheticPiano.Stroke(pitch: $0, start: 0.02, length: 0.6) }, seconds: 0.5)
        let analyzer = PitchAnalyzer(sampleRate: piano.sampleRate)
        let end = Int(time * piano.sampleRate) + analyzer.frameSize / 2
        return analyzer.analyze(Array(audio[0..<min(end, audio.count)]))
    }

    func testFFTFindsASineWave() {
        let fft = FFT(size: 1024)
        let signal = (0..<1024).map { Float(sin(2.0 * Double.pi * 50.0 * Double($0) / 1024.0)) }
        let magnitudes = fft.magnitudes(signal)
        let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] }
        XCTAssertEqual(peak, 50)
        XCTAssertEqual(magnitudes[50], 512, accuracy: 1)
        XCTAssertLessThan(magnitudes[200], 1)
    }

    func testSingleNotesAcrossTheBeginnerRange() {
        var wrong: [String] = []
        for pitch in 43...88 {
            let detected = frame(playing: [pitch]).detected
            if detected != [pitch] {
                wrong.append("\(KeyboardLayout.name(of: pitch, withOctave: true)) heard as \(detected)")
            }
        }
        XCTAssertEqual(wrong, [], "single notes G2 to E6")
    }

    func testSilenceAndHissGiveNothing() {
        let analyzer = PitchAnalyzer(sampleRate: 44_100)
        XCTAssertEqual(analyzer.analyze([Float](repeating: 0, count: 4096)).detected, [])
        var piano = SyntheticPiano()
        piano.noise = 0.05
        let hiss = piano.render([], seconds: 0.2)
        XCTAssertEqual(analyzer.analyze(hiss).detected, [])
        XCTAssertEqual(analyzer.analyze([0, 1, 0]).detected, [])
    }

    func testWrongNotesAreNotAccepted() {
        // (expected, actually played)
        let cases: [(Int, Int)] = [
            (60, 72), // an octave too high
            (72, 60), // an octave too low
            (72, 53), // F3, whose third partial is C5
            (60, 65), (60, 61), (60, 59), (64, 62), (67, 55), (48, 55), (55, 48), (76, 64), (52, 64)
        ]
        var failures: [String] = []
        for (expected, played) in cases {
            if frame(playing: [played]).accepts(expected, alongside: [expected]) {
                failures.append("\(played) passed for \(expected)")
            }
        }
        XCTAssertEqual(failures, [])
    }

    func testChordsAreAcceptedNoteByNote() {
        let chords: [[Int]] = [[48, 64], [48, 67], [53, 69], [55, 62, 71], [48, 64, 67], [57, 72], [45, 60, 64], [60, 64, 67]]
        var failures: [String] = []
        for chord in chords {
            let analysed = frame(playing: chord)
            for pitch in chord where !analysed.accepts(pitch, alongside: Set(chord)) {
                failures.append("\(pitch) missing from \(chord)")
            }
            // A neighbouring wrong note must still be refused.
            let stranger = chord[chord.count - 1] + 1
            if analysed.accepts(stranger, alongside: Set(chord + [stranger])) {
                failures.append("\(stranger) accepted in \(chord)")
            }
        }
        XCTAssertEqual(failures, [])
    }

    func testOneNoteOfAChordIsNotTheWholeChord() {
        // Left hand C3 alone must not satisfy "C3 and E4 together".
        let analysed = frame(playing: [48])
        XCTAssertTrue(analysed.accepts(48, alongside: [48, 64]))
        XCTAssertFalse(analysed.accepts(64, alongside: [48, 64]))
    }

    func testToleratesAPianoThatIsSlightlyOutOfTune() {
        for cents in [-18.0, 18.0] {
            var wrong: [String] = []
            for pitch in stride(from: 48, through: 84, by: 1) {
                var piano = SyntheticPiano()
                piano.detuneCents = cents
                let audio = piano.render([.init(pitch: pitch, start: 0.02, length: 0.6)], seconds: 0.4)
                let detected = PitchAnalyzer(sampleRate: piano.sampleRate).analyze(audio).detected
                if detected != [pitch] { wrong.append("\(pitch) heard as \(detected)") }
            }
            XCTAssertEqual(wrong, [], "piano \(cents) cents off")
        }
    }

    func testWorksAtOtherSampleRatesAndWithMoreNoise() {
        for rate in [44_100.0, 48_000.0] {
            var piano = SyntheticPiano()
            piano.sampleRate = rate
            piano.noise = 0.01
            let audio = piano.render([.init(pitch: 48, start: 0.02, length: 0.6), .init(pitch: 64, start: 0.02, length: 0.6)], seconds: 0.4)
            let analysed = PitchAnalyzer(sampleRate: rate).analyze(audio)
            XCTAssertEqual(analysed.detected, [48, 64], "at \(rate) Hz")
        }
    }
}

final class WaitTrackerTests: XCTestCase {

    private func score(_ notes: [(Int, Double, Double, Hand)]) -> Score {
        let built = notes.enumerated().map { index, n in
            Note(id: index, pitch: n.0, onset: n.1, duration: n.2, hand: n.3, bar: Int(n.1 / 4))
        }
        let bars = (0..<4).map { Bar(index: $0, number: String($0 + 1), start: Double($0) * 4, length: 4, timeSignature: .common) }
        return Score(title: "t", composer: "", notes: built, bars: bars, tempos: [TempoEvent(beat: 0, bpm: 120)],
                     keyFifths: 0, source: .musicXML)
    }

    func testStepsGroupNotesThatStartTogether() {
        let tracker = WaitTracker(score: score([(48, 0, 4, .left), (64, 0, 1, .right), (64, 1, 1, .right), (67, 2, 2, .right)]))
        XCTAssertEqual(tracker.steps, [.init(onset: 0, pitches: [48, 64]), .init(onset: 1, pitches: [64], context: [48]),
                                       .init(onset: 2, pitches: [67], context: [48, 64])])
        let rightOnly = WaitTracker(score: score([(48, 0, 4, .left), (64, 0, 1, .right), (64, 1, 1, .right)]), hands: [.right])
        XCTAssertEqual(rightOnly.steps.map(\.pitches), [[64], [64]])
    }

    func testHoldSeekAndSkip() {
        var tracker = WaitTracker(score: score([(60, 1, 1, .right), (62, 2, 1, .right), (64, 3, 1, .right)]))
        XCTAssertEqual(tracker.hold(0.5), 0.5)
        XCTAssertEqual(tracker.hold(1.7), 1.0)
        tracker.skip()
        XCTAssertEqual(tracker.hold(2.9), 2.0)
        tracker.seek(to: 2.5)
        XCTAssertEqual(tracker.pendingStep?.pitches, [64])
        tracker.skip()
        XCTAssertTrue(tracker.isFinished)
        XCTAssertEqual(tracker.hold(99), 99)
    }

    /// Plays `strokes` to a tracker the way the app does: the playhead moves at the score tempo and is
    /// held at each step until the step is heard. Returns the tracker and how long the playhead stood still.
    private func perform(_ strokes: [SyntheticPiano.Stroke], on score: Score, hands: Set<Hand> = [.left, .right],
                         seconds: Double, bpm: Double = 120) -> (tracker: WaitTracker, heldSeconds: Double) {
        var piano = SyntheticPiano()
        let audio = piano.render(strokes, seconds: seconds)
        let analyzer = PitchAnalyzer(sampleRate: piano.sampleRate)
        var tracker = WaitTracker(score: score, hands: hands)
        let hop = 1024
        let dt = Double(hop) / piano.sampleRate
        var beat = -1.0   // one beat of lead-in
        var held = 0.0
        var position = analyzer.frameSize
        // The performer starts one beat late too, so the audio is shifted by the lead-in.
        while position <= audio.count {
            let frame = analyzer.analyze(Array(audio[(position - analyzer.frameSize)..<position]))
            tracker.hear(frame, playhead: beat)
            let proposed = beat + dt * bpm / 60
            let allowed = tracker.hold(proposed)
            if allowed < proposed - 1e-9 { held += dt }
            beat = allowed
            position += hop
        }
        return (tracker, held)
    }

    /// Strokes for a faithful performance of `score` at `bpm`, starting after a one-beat lead-in.
    private func faithfulStrokes(_ score: Score, bpm: Double = 120, upTo beatLimit: Double = .infinity,
                                 changing: (Note) -> Int? = { $0.pitch }) -> [SyntheticPiano.Stroke] {
        let secondsPerBeat = 60 / bpm
        return score.notes.filter { $0.onset < beatLimit }.compactMap { note in
            guard let pitch = changing(note) else { return nil }
            // Keys are released a little early, as a player does before the next note.
            let length = max(note.duration * secondsPerBeat * 0.85, 0.12)
            return SyntheticPiano.Stroke(pitch: pitch, start: (note.onset + 1) * secondsPerBeat + 0.09, length: length)
        }
    }

    func testRepeatedNotesNeedANewStroke() {
        let piece = score([(64, 0, 1, .right), (64, 1, 1, .right), (64, 2, 1, .right), (67, 3, 1, .right)])
        // Three separate strokes, then the G.
        let good = perform(faithfulStrokes(piece), on: piece, seconds: 3.5)
        XCTAssertTrue(good.tracker.isFinished)
        // One long E held across the three E steps: only the first may count.
        let lazy = perform([.init(pitch: 64, start: 0.59, length: 2.5)], on: piece, seconds: 3.0)
        XCTAssertEqual(lazy.tracker.nextIndex, 1)
    }

    func testAHeldBassNoteDoesNotCountTwice() {
        // Left hand holds C3 for a bar, then must strike it again.
        let piece = score([(48, 0, 4, .left), (64, 0, 2, .right), (67, 2, 2, .right), (48, 4, 4, .left), (64, 4, 2, .right)])
        let lazy = perform([.init(pitch: 48, start: 0.59, length: 5.0),
                            .init(pitch: 64, start: 0.59, length: 0.9),
                            .init(pitch: 67, start: 1.59, length: 0.9),
                            .init(pitch: 64, start: 2.59, length: 0.9)], on: piece, seconds: 4.5)
        XCTAssertEqual(lazy.tracker.nextIndex, 2, "the second C3 was never struck")
        let good = perform(faithfulStrokes(piece), on: piece, seconds: 4.5)
        XCTAssertTrue(good.tracker.isFinished)
    }

    private func bundledScore(_ file: String) throws -> Score {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/PianoTutor/Scores/\(file)")
        try XCTSkipIf(!FileManager.default.fileExists(atPath: url.path), "Scores folder not present")
        return try ScoreLoader.load(url: url)
    }

    func testFollowsAFaithfulPerformanceOfTheArrangements() throws {
        for file in ["jingle-bells-easy.musicxml", "silent-night-easy.musicxml", "ode-to-joy-easy.musicxml",
                     "amazing-grace-easy.musicxml", "greensleeves-easy.musicxml", "deck-the-halls-easy.musicxml"] {
            let piece = try bundledScore(file)
            let bpm = piece.tempos[0].bpm
            let limit = 24.0   // the first 24 beats keep the test quick
            let strokes = faithfulStrokes(piece, bpm: bpm, upTo: limit)
            let seconds = (limit + 2) * 60 / bpm
            let result = perform(strokes, on: piece, seconds: seconds, bpm: bpm)
            let expectedSteps = WaitTracker(score: piece).steps.filter { $0.onset < limit }.count
            XCTAssertGreaterThanOrEqual(result.tracker.nextIndex, expectedSteps, "\(file): stuck at step \(result.tracker.nextIndex) of \(expectedSteps): \(String(describing: result.tracker.pendingStep))")
            // The playhead should hardly ever have to wait for a player who is on time.
            XCTAssertLessThan(result.heldSeconds / Double(expectedSteps), 0.12, "\(file): waited \(result.heldSeconds) s in total")
            print("LISTENING \(file): \(expectedSteps) steps followed, playhead held \(String(format: "%.2f", result.heldSeconds)) s in total")
        }
    }

    func testStopsAtAWrongNote() throws {
        let piece = try bundledScore("jingle-bells-easy.musicxml")
        // The right hand plays the fourth melody note a semitone too high, then stops playing.
        let melody = piece.notes.filter { $0.hand == .right }
        let wrong = melody[3]
        let strokes = faithfulStrokes(piece, upTo: wrong.onset + 0.5) { $0.id == wrong.id ? $0.pitch + 1 : $0.pitch }
        let result = perform(strokes, on: piece, seconds: (wrong.onset + 1) * 0.5 + 1.2)
        let stuckAt = try XCTUnwrap(result.tracker.pendingStep)
        XCTAssertEqual(stuckAt.onset, wrong.onset)
        XCTAssertGreaterThan(result.heldSeconds, 0.8)

        // Played correctly, the same passage goes straight through.
        let good = perform(faithfulStrokes(piece, upTo: wrong.onset + 0.5), on: piece, seconds: (wrong.onset + 1) * 0.5 + 1.2)
        XCTAssertGreaterThan(try XCTUnwrap(good.tracker.pendingStep).onset, wrong.onset)
    }

    func testAWrongNoteInEitherHandBlocksEveryArrangement() throws {
        // For each arrangement: replace one note at a time by its upper neighbour and check that the
        // step it belongs to is not passed while only that wrong version is played.
        var slipped = 0
        var slippedOctaves = 0
        var total = 0
        for file in ["jingle-bells-easy.musicxml", "silent-night-easy.musicxml", "ode-to-joy-easy.musicxml",
                     "amazing-grace-easy.musicxml", "greensleeves-easy.musicxml", "deck-the-halls-easy.musicxml"] {
            let piece = try bundledScore(file)
            let bpm = piece.tempos[0].bpm
            for victim in piece.notes.filter({ $0.onset < 10 }) {
                let strokes = faithfulStrokes(piece, bpm: bpm, upTo: victim.onset + 0.01) { $0.id == victim.id ? $0.pitch + 1 : $0.pitch }
                let result = perform(strokes, on: piece, seconds: (victim.onset + 1) * 60 / bpm + 1.0, bpm: bpm)
                total += 1
                if let pending = result.tracker.pendingStep, pending.onset <= victim.onset + 1e-6 { continue }
                // Known limit: a note doubled an octave below in the same step has no overtone of its
                // own, so a wrong key there can pass.
                let together = piece.notes.filter { abs($0.onset - victim.onset) < 1e-6 }.map(\.pitch)
                if together.contains(victim.pitch - 12) {
                    slippedOctaves += 1
                } else {
                    slipped += 1
                    print("LISTENING false accept in \(file): \(victim.pitch) at beat \(victim.onset) played a semitone high")
                }
            }
        }
        print("LISTENING wrong-note check: \(total) wrong notes tried, \(slippedOctaves) slipped through under an octave doubling, \(slipped) otherwise")
        XCTAssertEqual(slipped, 0)
        XCTAssertLessThanOrEqual(slippedOctaves, 6)
    }

    func testRightHandOnlyIgnoresTheLeftHand() throws {
        let piece = try bundledScore("ode-to-joy-easy.musicxml")
        let strokes = faithfulStrokes(piece, bpm: 100, upTo: 16) { $0.hand == .right ? $0.pitch : nil }
        let result = perform(strokes, on: piece, hands: [.right], seconds: 18 * 0.6, bpm: 100)
        let expected = WaitTracker(score: piece, hands: [.right]).steps.filter { $0.onset < 16 }.count
        XCTAssertGreaterThanOrEqual(result.tracker.nextIndex, expected)
        // With both hands expected, the same right-hand-only playing must get stuck on the first step.
        let both = perform(strokes, on: piece, seconds: 4, bpm: 100)
        XCTAssertEqual(both.tracker.nextIndex, 0)
    }
}
