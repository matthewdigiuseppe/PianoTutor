import Foundation
import PianoCore

/// One entry of the bundled starter library (see Scores/generated.json and Scores/external.json).
struct Piece: Identifiable, Hashable, Decodable {
    let id: String
    let file: String
    let title: String
    let composer: String
    let arranger: String?
    let sourceURL: String
    let licence: String
    let difficulty: Int
    let tags: [String]
    /// A small picture for the song card.
    let emoji: String?

    /// Short title for cards and the navigation bar: no "(easy)", no catalogue number.
    /// The full title stays in the manifest and on the "About this music" sheet.
    var displayTitle: String {
        var short = title
        if let range = short.range(of: " (") { short = String(short[..<range.lowerBound]) }
        if let range = short.range(of: ", ") { short = String(short[..<range.lowerBound]) }
        return short
    }

    var difficultyLabel: String {
        switch difficulty {
        case ...1: return "Starter"
        case 2: return "Easy"
        case 3: return "Medium"
        case 4: return "Hard"
        default: return "Very hard"
        }
    }
}

/// A piece that has been read from disk and is ready to play.
struct LoadedPiece {
    let score: Score
    /// The original MusicXML text for the sheet-music view; nil for MIDI files.
    let musicXML: String?
}

enum Library {
    private static let manifestNames = ["generated.json", "external.json"]

    static var scoresFolder: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Scores", isDirectory: true)
    }

    static func bundledPieces() -> [Piece] {
        guard let folder = scoresFolder else { return [] }
        var pieces: [Piece] = []
        for name in manifestNames {
            let url = folder.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { continue }
            do {
                pieces += try JSONDecoder().decode([Piece].self, from: data)
            } catch {
                print("PianoTutor: could not read \(name): \(error)")
            }
        }
        return pieces.sorted { ($0.difficulty, $0.title) < ($1.difficulty, $1.title) }
    }

    static func load(_ piece: Piece) throws -> LoadedPiece {
        guard let url = scoresFolder?.appendingPathComponent(piece.file) else {
            throw ImportError.malformed("the Scores folder is missing from the app")
        }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()
        let score = try ScoreLoader.load(data: data, fileExtension: ext, fallbackTitle: piece.title)
        let xml = ScoreLoader.musicXMLExtensions.contains(ext) ? String(data: data, encoding: .utf8) : nil
        return LoadedPiece(score: score, musicXML: xml)
    }
}
