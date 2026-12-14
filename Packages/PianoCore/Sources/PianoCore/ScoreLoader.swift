import Foundation

/// Picks the importer from the file extension.
public enum ScoreLoader {
    public static let musicXMLExtensions: Set<String> = ["musicxml", "xml"]
    public static let midiExtensions: Set<String> = ["mid", "midi"]

    public static func load(url: URL) throws -> Score {
        let data = try Data(contentsOf: url)
        let name = url.deletingPathExtension().lastPathComponent
        return try load(data: data, fileExtension: url.pathExtension, fallbackTitle: name)
    }

    public static func load(data: Data, fileExtension: String, fallbackTitle: String) throws -> Score {
        let ext = fileExtension.lowercased()
        if musicXMLExtensions.contains(ext) {
            return try MusicXMLImporter.importScore(data: data, fallbackTitle: fallbackTitle)
        }
        if midiExtensions.contains(ext) {
            return try MIDIImporter.importScore(data: data, fallbackTitle: fallbackTitle)
        }
        if ext == "mxl" {
            throw ImportError.unsupported("compressed .mxl (planned for the library milestone)")
        }
        throw ImportError.unsupported(".\(ext) files")
    }
}
