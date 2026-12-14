import XCTest
@testable import PianoCore

final class KeyboardLayoutTests: XCTestCase {
    func testCoversWholeOctaves() {
        let layout = KeyboardLayout(covering: 55...77, minimumOctaves: 2)
        XCTAssertEqual(layout.lowest, 48)   // C3
        XCTAssertEqual(layout.highest, 83)  // B5
        XCTAssertEqual(layout.whiteKeyCount, 21)
        XCTAssertEqual(layout.whitePitches.count, 21)
        XCTAssertEqual(layout.blackPitches.count, 15)
    }

    func testWidensToMinimum() {
        let layout = KeyboardLayout(covering: 60...64, minimumOctaves: 3)
        XCTAssertEqual((layout.highest - layout.lowest + 1) / 12, 3)
        XCTAssertTrue(layout.pitches.contains(60))
        XCTAssertEqual(layout.lowest % 12, 0)
        let empty = KeyboardLayout(covering: nil)
        XCTAssertTrue(empty.pitches.contains(60))
    }

    func testKeyFrames() throws {
        let layout = KeyboardLayout(covering: 48...71, minimumOctaves: 2)
        let c = try XCTUnwrap(layout.frame(for: 48))
        XCTAssertEqual(c.x, 0)
        XCTAssertEqual(c.width, 1)
        let cSharp = try XCTUnwrap(layout.frame(for: 49))
        XCTAssertEqual(cSharp.x, 0.7, accuracy: 1e-9)
        XCTAssertEqual(cSharp.width, 0.6, accuracy: 1e-9)
        let middleC = try XCTUnwrap(layout.frame(for: 60))
        XCTAssertEqual(middleC.x, 7)
        XCTAssertNil(layout.frame(for: 47))
        XCTAssertNil(layout.frame(for: 72))
    }

    func testNames() {
        XCTAssertEqual(KeyboardLayout.name(of: 60, withOctave: true), "C4")
        XCTAssertEqual(KeyboardLayout.name(of: 66), "F♯")
        XCTAssertTrue(KeyboardLayout.isBlack(61))
        XCTAssertFalse(KeyboardLayout.isBlack(64))
    }
}
