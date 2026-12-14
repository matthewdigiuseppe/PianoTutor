import XCTest
@testable import PianoCore

final class TempoMapTests: XCTestCase {
    func testPiecewiseConversion() {
        let map = TempoMap([TempoEvent(beat: 0, bpm: 120), TempoEvent(beat: 4, bpm: 60)])
        XCTAssertEqual(map.seconds(atBeat: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(map.seconds(atBeat: 4), 2, accuracy: 1e-9)
        XCTAssertEqual(map.seconds(atBeat: 6), 4, accuracy: 1e-9)
        XCTAssertEqual(map.beat(atSeconds: 1), 2, accuracy: 1e-9)
        XCTAssertEqual(map.beat(atSeconds: 3), 5, accuracy: 1e-9)
        XCTAssertEqual(map.bpm(atBeat: 3.9), 120)
        XCTAssertEqual(map.bpm(atBeat: 4), 60)
    }

    func testEmptyDefaultsTo120() {
        let map = TempoMap([])
        XCTAssertEqual(map.seconds(atBeat: 2), 1, accuracy: 1e-9)
    }

    func testLateFirstTempoAppliesFromTheStart() {
        let map = TempoMap([TempoEvent(beat: 8, bpm: 60)])
        XCTAssertEqual(map.seconds(atBeat: 1), 1, accuracy: 1e-9)
    }

    func testScoreQueries() {
        let notes = [
            Note(id: 0, pitch: 60, onset: 0, duration: 2, hand: .right, bar: 0),
            Note(id: 1, pitch: 64, onset: 1, duration: 1, hand: .right, bar: 0),
            Note(id: 2, pitch: 48, onset: 4, duration: 4, hand: .left, bar: 1)
        ]
        let bars = [Bar(index: 0, number: "1", start: 0, length: 4, timeSignature: .common),
                    Bar(index: 1, number: "2", start: 4, length: 4, timeSignature: .common)]
        let score = Score(title: "t", composer: "", notes: notes, bars: bars,
                          tempos: [TempoEvent(beat: 0, bpm: 120)], keyFifths: 0, source: .musicXML)
        XCTAssertEqual(score.soundingNotes(at: 1.5).map(\.id), [0, 1])
        XCTAssertEqual(score.soundingNotes(at: 2).map(\.id), [])
        XCTAssertEqual(Array(score.notes(startingIn: 0.5..<4.5)).map(\.id), [1, 2])
        XCTAssertEqual(score.pitchRange, 48...64)
        XCTAssertEqual(score.totalBeats, 8)
    }
}
