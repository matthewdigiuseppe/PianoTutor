import XCTest
@testable import PianoCore

/// Every bundled score must load. Runs against the app's Scores folder in the repository.
final class StarterLibraryTests: XCTestCase {

    private var scoresFolder: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // PianoCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // PianoCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("App/PianoTutor/Scores")
    }

    private struct Entry: Decodable {
        let id: String
        let file: String
        let title: String
        let licence: String
        let sourceURL: String
    }

    private func manifestEntries() throws -> [Entry] {
        var entries: [Entry] = []
        for name in ["generated.json", "external.json"] {
            let url = scoresFolder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            entries += try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))
        }
        return entries
    }

    func testEveryManifestEntryLoads() throws {
        let entries = try manifestEntries()
        try XCTSkipIf(entries.isEmpty, "Scores folder not present next to the package")
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count, "duplicate ids in the manifest")
        for entry in entries {
            XCTAssertFalse(entry.licence.isEmpty, "\(entry.id) has no licence")
            XCTAssertFalse(entry.sourceURL.isEmpty, "\(entry.id) has no source")
            let score = try ScoreLoader.load(url: scoresFolder.appendingPathComponent(entry.file))
            XCTAssertGreaterThan(score.notes.count, 10, entry.id)
            XCTAssertGreaterThan(score.bars.count, 3, entry.id)
            XCTAssertTrue(score.notes.contains { $0.hand == .left }, "\(entry.id) has no left hand")
            XCTAssertTrue(score.notes.contains { $0.hand == .right }, "\(entry.id) has no right hand")
            XCTAssertTrue(score.notes.allSatisfy { $0.duration > 0 && $0.onset >= 0 }, entry.id)
            XCTAssertTrue(score.notes.allSatisfy { $0.end <= score.totalBeats + 1e-6 }, entry.id)
            let seconds = score.tempoMap.seconds(atBeat: score.totalBeats)
            XCTAssertGreaterThan(seconds, 5, entry.id)
            let left = score.notes.filter { $0.hand == .left }
            let right = score.notes.filter { $0.hand == .right }
            let meanLeft = left.reduce(0) { $0 + $1.pitch } / max(left.count, 1)
            let meanRight = right.reduce(0) { $0 + $1.pitch } / max(right.count, 1)
            XCTAssertLessThan(meanLeft, meanRight, "\(entry.id): hands look swapped")
            print("LIBRARY \(entry.id): \(score.bars.count) bars, \(right.count) RH (mean \(meanRight)) / \(left.count) LH (mean \(meanLeft)), "
                  + "\(Int(score.tempos[0].bpm)) bpm, \(Int(seconds)) s, range \(score.pitchRange!)")
        }
    }

    func testEveryScoreFileIsInTheManifest() throws {
        let entries = try manifestEntries()
        try XCTSkipIf(entries.isEmpty, "Scores folder not present next to the package")
        let listed = Set(entries.map(\.file))
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: scoresFolder.path)
            .filter { !$0.hasSuffix(".json") && !$0.hasPrefix(".") && !$0.hasSuffix(".md") }
        XCTAssertEqual(Set(onDisk), listed)
    }

    func testAmazingGraceArrangement() throws {
        let url = scoresFolder.appendingPathComponent("amazing-grace-easy.musicxml")
        try XCTSkipIf(!FileManager.default.fileExists(atPath: url.path), "arrangement not generated")
        let score = try ScoreLoader.load(url: url)
        XCTAssertEqual(score.title, "Amazing Grace (easy)")
        XCTAssertEqual(score.keyFifths, 1)
        XCTAssertEqual(score.tempos, [TempoEvent(beat: 0, bpm: 80)])
        XCTAssertEqual(score.bars.count, 17)
        XCTAssertEqual(score.bars.first?.length, 1)   // pickup
        XCTAssertEqual(score.bars.last?.length, 2)
        XCTAssertEqual(score.totalBeats, 48)
        // The melody opens D4, G4, B4, G4 and the tied D5 lasts five beats.
        let right = score.notes.filter { $0.hand == .right }
        XCTAssertEqual(right.prefix(4).map(\.pitch), [62, 67, 71, 67])
        XCTAssertEqual(right.first { $0.pitch == 74 }?.duration, 5)
    }
}
