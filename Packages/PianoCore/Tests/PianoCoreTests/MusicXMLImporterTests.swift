import XCTest
@testable import PianoCore

final class MusicXMLImporterTests: XCTestCase {

    private func note(_ step: String, _ octave: Int, _ duration: Int, staff: Int, chord: Bool = false,
                      alter: Int? = nil, tie: [String] = []) -> String {
        let chordTag = chord ? "<chord/>" : ""
        let alterTag = alter.map { "<alter>\($0)</alter>" } ?? ""
        let ties = tie.map { "<tie type=\"\($0)\"/>" }.joined()
        return "<note>\(chordTag)<pitch><step>\(step)</step>\(alterTag)<octave>\(octave)</octave></pitch>"
            + "<duration>\(duration)</duration>\(ties)<voice>1</voice><staff>\(staff)</staff></note>"
    }

    private func document(_ parts: String, partList: String = "<score-part id=\"P1\"><part-name>Piano</part-name></score-part>") -> Data {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
        <score-partwise version="4.0">
          <work><work-title>Test Piece</work-title></work>
          <identification><creator type="composer">A. Composer</creator></identification>
          <part-list>\(partList)</part-list>
          \(parts)
        </score-partwise>
        """
        return Data(xml.utf8)
    }

    func testTwoStavesChordsBackupAndTies() throws {
        let measure1 = """
        <measure number="1">
          <attributes><divisions>2</divisions><key><fifths>1</fifths></key>
            <time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
          <direction><direction-type><words>Andante</words></direction-type><sound tempo="90"/></direction>
          \(note("C", 4, 2, staff: 1))
          \(note("E", 4, 4, staff: 1))
          \(note("G", 4, 4, staff: 1, chord: true))
          <note><rest/><duration>2</duration><voice>1</voice><staff>1</staff></note>
          <backup><duration>8</duration></backup>
          \(note("C", 3, 8, staff: 2, tie: ["start"]))
        </measure>
        """
        let measure2 = """
        <measure number="2">
          \(note("F", 4, 8, staff: 1, alter: 1))
          <backup><duration>8</duration></backup>
          \(note("C", 3, 8, staff: 2, tie: ["stop"]))
        </measure>
        """
        let score = try MusicXMLImporter.importScore(data: document("<part id=\"P1\">\(measure1)\(measure2)</part>"))

        XCTAssertEqual(score.title, "Test Piece")
        XCTAssertEqual(score.composer, "A. Composer")
        XCTAssertEqual(score.keyFifths, 1)
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 90)])
        XCTAssertEqual(score.bars.map(\.length), [4, 4])
        XCTAssertEqual(score.bars.map(\.start), [0, 4])
        XCTAssertEqual(score.totalBeats, 8)

        // Sorted by onset then pitch: C3 (tied across the bar line), C4, E4, G4, F#4.
        XCTAssertEqual(score.notes.map(\.pitch), [48, 60, 64, 67, 66])
        XCTAssertEqual(score.notes.map(\.onset), [0, 0, 1, 1, 4])
        XCTAssertEqual(score.notes.map(\.duration), [8, 1, 2, 2, 4])
        XCTAssertEqual(score.notes.map(\.hand), [.left, .right, .right, .right, .right])
        XCTAssertEqual(score.notes.map(\.bar), [0, 0, 0, 0, 1])
        XCTAssertEqual(score.notes.map(\.id), [0, 1, 2, 3, 4])
    }

    func testPickupBarIsShort() throws {
        let pickup = """
        <measure number="0" implicit="yes">
          <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
          \(note("G", 4, 1, staff: 1))
        </measure>
        """
        let full = "<measure number=\"1\">\(note("C", 5, 3, staff: 1))</measure>"
        let score = try MusicXMLImporter.importScore(data: document("<part id=\"P1\">\(pickup)\(full)</part>"))
        XCTAssertEqual(score.bars.map(\.length), [1, 3])
        XCTAssertEqual(score.bars.map(\.number), ["0", "1"])
        XCTAssertEqual(score.notes.map(\.onset), [0, 1])
        XCTAssertEqual(score.notes.map(\.hand), [.right, .right])
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 120)])
        XCTAssertEqual(score.barIndex(at: 0.5), 0)
        XCTAssertEqual(score.barIndex(at: 1.0), 1)
        XCTAssertEqual(score.barIndex(at: 99), 1)
    }

    func testTwoSingleStaffPartsBecomeTwoHands() throws {
        let attributes = "<attributes><divisions>1</divisions></attributes>"
        let right = "<part id=\"P1\"><measure number=\"1\">\(attributes)\(note("E", 5, 4, staff: 1))</measure></part>"
        let left = "<part id=\"P2\"><measure number=\"1\">\(attributes)\(note("C", 3, 4, staff: 1))</measure></part>"
        let list = "<score-part id=\"P1\"><part-name>RH</part-name></score-part><score-part id=\"P2\"><part-name>LH</part-name></score-part>"
        let score = try MusicXMLImporter.importScore(data: document(right + left, partList: list))
        XCTAssertEqual(score.notes.map(\.pitch), [48, 76])
        XCTAssertEqual(score.notes.map(\.hand), [.left, .right])
    }

    func testMetronomeMarkWithDottedBeat() throws {
        let measure = """
        <measure number="1">
          <attributes><divisions>2</divisions><time><beats>6</beats><beat-type>8</beat-type></time></attributes>
          <direction><direction-type><metronome><beat-unit>quarter</beat-unit><beat-unit-dot/><per-minute>60</per-minute></metronome></direction-type></direction>
          \(note("A", 4, 6, staff: 1))
        </measure>
        """
        let score = try MusicXMLImporter.importScore(data: document("<part id=\"P1\">\(measure)</part>"))
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 90)])
        XCTAssertEqual(score.bars[0].timeSignature, TimeSignature(beats: 6, beatType: 8))
        XCTAssertEqual(score.bars[0].length, 3)
    }

    func testRejectsBadInput() {
        XCTAssertThrowsError(try MusicXMLImporter.importScore(data: Data("not xml at all".utf8)))
        XCTAssertThrowsError(try MusicXMLImporter.importScore(data: Data("<score-timewise/>".utf8))) { error in
            XCTAssertEqual(error as? ImportError, .unsupported("score-timewise MusicXML"))
        }
        XCTAssertThrowsError(try MusicXMLImporter.importScore(data: document("<part id=\"P1\"><measure number=\"1\"/></part>"))) { error in
            XCTAssertEqual(error as? ImportError, .empty)
        }
    }
}
