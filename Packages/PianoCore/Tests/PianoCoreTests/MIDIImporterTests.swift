import XCTest
@testable import PianoCore

final class MIDIImporterTests: XCTestCase {

    private func variableLength(_ value: Int) -> [UInt8] {
        var bytes: [UInt8] = [UInt8(value & 0x7F)]
        var rest = value >> 7
        while rest > 0 {
            bytes.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
            rest >>= 7
        }
        return bytes
    }

    private func chunk(_ tag: String, _ body: [UInt8]) -> [UInt8] {
        let n = body.count
        return Array(tag.utf8) + [UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)] + body
    }

    private func header(format: Int, tracks: Int, ppq: Int) -> [UInt8] {
        chunk("MThd", [0, UInt8(format), 0, UInt8(tracks), UInt8(ppq >> 8), UInt8(ppq & 0xFF)])
    }

    private func name(_ text: String) -> [UInt8] {
        [0x00, 0xFF, 0x03, UInt8(text.utf8.count)] + Array(text.utf8)
    }

    private let endOfTrack: [UInt8] = [0x00, 0xFF, 0x2F, 0x00]

    func testFormat1WithNamedHandsTempoAndTimeSignature() throws {
        let conductor = chunk("MTrk",
            [0x00, 0xFF, 0x51, 0x03, 0x09, 0x27, 0xC0]      // 600000 us per quarter = 100 bpm
            + [0x00, 0xFF, 0x58, 0x04, 0x03, 0x02, 0x18, 0x08] // 3/4
            + endOfTrack)
        // Right hand: C5 for one beat, then (running status) E5 for one beat ending with velocity-0 note-on.
        let right = chunk("MTrk", name("Piano: Right")
            + [0x00, 0x90, 72, 90] + variableLength(480) + [0x80, 72, 0]
            + [0x00, 0x90, 76, 70] + variableLength(480) + [76, 0]
            + endOfTrack)
        let left = chunk("MTrk", name("Piano: Left")
            + [0x00, 0x91, 48, 60] + variableLength(1440) + [0x81, 48, 0]
            + endOfTrack)
        let data = Data(header(format: 1, tracks: 3, ppq: 480) + conductor + right + left)

        let score = try MIDIImporter.importScore(data: data, fallbackTitle: "Fallback")
        XCTAssertEqual(score.title, "Fallback")
        XCTAssertEqual(score.source, .midi)
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 100)])
        XCTAssertEqual(score.bars.count, 1)
        XCTAssertEqual(score.bars[0].timeSignature, TimeSignature(beats: 3, beatType: 4))
        XCTAssertEqual(score.bars[0].length, 3)
        XCTAssertEqual(score.notes.map(\.pitch), [48, 72, 76])
        XCTAssertEqual(score.notes.map(\.onset), [0, 0, 1])
        XCTAssertEqual(score.notes.map(\.duration), [3, 1, 1])
        XCTAssertEqual(score.notes.map(\.hand), [.left, .right, .right])
        XCTAssertEqual(score.notes.map(\.velocity), [60, 90, 70])
    }

    func testUnnamedTracksSplitByAveragePitch() throws {
        let low = chunk("MTrk", [0x00, 0x90, 40, 64] + variableLength(96) + [0x80, 40, 0] + endOfTrack)
        let high = chunk("MTrk", [0x00, 0x90, 80, 64] + variableLength(96) + [0x80, 80, 0] + endOfTrack)
        let score = try MIDIImporter.importScore(data: Data(header(format: 1, tracks: 2, ppq: 96) + low + high))
        XCTAssertEqual(score.notes.map(\.hand), [.left, .right])
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 120)])
        XCTAssertEqual(score.bars[0].length, 4)
    }

    func testFormat0SingleChannelSplitsAtMiddleC() throws {
        let track = chunk("MTrk",
            [0x00, 0x90, 59, 64, 0x00, 60, 64] + variableLength(960) + [0x80, 59, 0, 0x00, 60, 0]
            + variableLength(3840) + [0x90, 62, 64] + variableLength(480) + [0x80, 62, 0]
            + endOfTrack)
        let score = try MIDIImporter.importScore(data: Data(header(format: 0, tracks: 1, ppq: 480) + track))
        XCTAssertEqual(score.notes.map(\.pitch), [59, 60, 62])
        XCTAssertEqual(score.notes.map(\.hand), [.left, .right, .right])
        XCTAssertEqual(score.notes.map(\.bar), [0, 0, 2])
        XCTAssertEqual(score.bars.count, 3)
    }

    func testRejectsBadInput() {
        XCTAssertThrowsError(try MIDIImporter.importScore(data: Data("RIFFxxxx".utf8)))
        XCTAssertThrowsError(try MIDIImporter.importScore(data: Data(header(format: 1, tracks: 0, ppq: 480)))) { error in
            XCTAssertEqual(error as? ImportError, .empty)
        }
        // SMPTE time division.
        let smpte = chunk("MThd", [0, 0, 0, 1, 0xE7, 0x28])
        XCTAssertThrowsError(try MIDIImporter.importScore(data: Data(smpte)))
    }

    func testHandHints() {
        XCTAssertEqual(MIDIImporter.handHint(fromName: "Piano RH"), .right)
        XCTAssertEqual(MIDIImporter.handHint(fromName: "lower staff"), .left)
        XCTAssertNil(MIDIImporter.handHint(fromName: "Bright Piano".replacingOccurrences(of: "Bright", with: "Grand")))
        XCTAssertNil(MIDIImporter.handHint(fromName: ""))
    }
}
