import Foundation

/// Which hand plays a note. Derived from the staff (MusicXML) or track (MIDI).
public enum Hand: String, Codable, Sendable, CaseIterable {
    case right
    case left
}

/// One sounding note. All times are in quarter-note beats from the start of the piece,
/// so they are independent of tempo.
public struct Note: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    /// MIDI note number (60 = middle C).
    public var pitch: Int
    /// Start, in quarter-note beats from the start of the piece.
    public var onset: Double
    /// Sounding length in quarter-note beats (tied notes are merged).
    public var duration: Double
    public var hand: Hand
    /// Index into `Score.bars`.
    public var bar: Int
    /// MIDI velocity 1...127.
    public var velocity: Int

    public var end: Double { onset + duration }

    public init(id: Int, pitch: Int, onset: Double, duration: Double, hand: Hand, bar: Int, velocity: Int = 80) {
        self.id = id
        self.pitch = pitch
        self.onset = onset
        self.duration = duration
        self.hand = hand
        self.bar = bar
        self.velocity = velocity
    }
}

public struct TimeSignature: Hashable, Codable, Sendable {
    public var beats: Int
    public var beatType: Int

    public init(beats: Int, beatType: Int) {
        self.beats = beats
        self.beatType = beatType
    }

    public static let common = TimeSignature(beats: 4, beatType: 4)

    /// Nominal bar length in quarter-note beats.
    public var quarterLength: Double { Double(beats) * 4.0 / Double(beatType) }
}

public struct Bar: Identifiable, Hashable, Codable, Sendable {
    /// 0-based position in the piece.
    public let index: Int
    /// Number as printed in the score ("0" or "X1" for a pickup bar is possible).
    public var number: String
    /// Start in quarter-note beats.
    public var start: Double
    /// Actual length in quarter-note beats (a pickup bar is shorter than nominal).
    public var length: Double
    public var timeSignature: TimeSignature

    public var id: Int { index }
    public var end: Double { start + length }

    public init(index: Int, number: String, start: Double, length: Double, timeSignature: TimeSignature) {
        self.index = index
        self.number = number
        self.start = start
        self.length = length
        self.timeSignature = timeSignature
    }
}

public struct TempoEvent: Hashable, Codable, Sendable {
    /// Position in quarter-note beats.
    public var beat: Double
    /// Quarter notes per minute.
    public var bpm: Double

    public init(beat: Double, bpm: Double) {
        self.beat = beat
        self.bpm = bpm
    }
}

public enum SourceFormat: String, Codable, Sendable {
    case musicXML
    case midi
}

/// The single internal representation that both importers produce.
public struct Score: Codable, Sendable {
    public var title: String
    public var composer: String
    /// Sorted by onset, then pitch.
    public var notes: [Note]
    public var bars: [Bar]
    /// Sorted by beat; always has an entry at beat 0.
    public var tempos: [TempoEvent]
    /// Key signature as a count of sharps (positive) or flats (negative).
    public var keyFifths: Int
    public var source: SourceFormat

    public init(title: String, composer: String, notes: [Note], bars: [Bar], tempos: [TempoEvent], keyFifths: Int, source: SourceFormat) {
        self.title = title
        self.composer = composer
        self.notes = notes
        self.bars = bars
        self.tempos = tempos
        self.keyFifths = keyFifths
        self.source = source
    }

    /// Length of the piece in quarter-note beats.
    public var totalBeats: Double {
        let lastBar = bars.last?.end ?? 0
        let lastNote = notes.map(\.end).max() ?? 0
        return max(lastBar, lastNote)
    }

    public var pitchRange: ClosedRange<Int>? {
        guard let low = notes.map(\.pitch).min(), let high = notes.map(\.pitch).max() else { return nil }
        return low...high
    }

    public var tempoMap: TempoMap { TempoMap(tempos) }

    /// Index of the bar containing `beat` (clamped to the first and last bar).
    public func barIndex(at beat: Double) -> Int {
        guard !bars.isEmpty else { return 0 }
        var low = 0
        var high = bars.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if bars[mid].start <= beat + 1e-9 { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// Notes sounding at `beat` (onset <= beat < end).
    public func soundingNotes(at beat: Double) -> [Note] {
        notes.filter { $0.onset <= beat + 1e-9 && beat < $0.end - 1e-9 }
    }

    /// Notes whose onset lies in `range`.
    public func notes(startingIn range: Range<Double>) -> ArraySlice<Note> {
        let lower = firstNoteIndex(onsetAtLeast: range.lowerBound)
        let upper = firstNoteIndex(onsetAtLeast: range.upperBound)
        return notes[lower..<upper]
    }

    /// Binary search: first index whose onset is >= `beat`.
    public func firstNoteIndex(onsetAtLeast beat: Double) -> Int {
        var low = 0
        var high = notes.count
        while low < high {
            let mid = (low + high) / 2
            if notes[mid].onset < beat { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

/// Converts between beats and seconds for a list of tempo changes.
public struct TempoMap: Sendable {
    private struct Segment: Sendable {
        var beat: Double
        var seconds: Double
        var bpm: Double
    }

    private let segments: [Segment]

    public init(_ events: [TempoEvent]) {
        var sorted = events.filter { $0.bpm > 0 }.sorted { $0.beat < $1.beat }
        if sorted.isEmpty || sorted[0].beat > 1e-9 {
            sorted.insert(TempoEvent(beat: 0, bpm: sorted.first?.bpm ?? 120), at: 0)
        }
        var result: [Segment] = []
        var seconds = 0.0
        for (i, event) in sorted.enumerated() {
            if i > 0 {
                let previous = sorted[i - 1]
                seconds += (event.beat - previous.beat) * 60.0 / previous.bpm
            }
            result.append(Segment(beat: event.beat, seconds: seconds, bpm: event.bpm))
        }
        segments = result
    }

    public func bpm(atBeat beat: Double) -> Double {
        segment(forBeat: beat).bpm
    }

    public func seconds(atBeat beat: Double) -> Double {
        let s = segment(forBeat: beat)
        return s.seconds + (beat - s.beat) * 60.0 / s.bpm
    }

    public func beat(atSeconds seconds: Double) -> Double {
        var chosen = segments[0]
        for s in segments where s.seconds <= seconds { chosen = s }
        return chosen.beat + (seconds - chosen.seconds) * chosen.bpm / 60.0
    }

    private func segment(forBeat beat: Double) -> Segment {
        var chosen = segments[0]
        for s in segments where s.beat <= beat + 1e-9 { chosen = s }
        return chosen
    }
}

public enum ImportError: Error, Equatable, CustomStringConvertible {
    case malformed(String)
    case unsupported(String)
    case empty

    public var description: String {
        switch self {
        case .malformed(let why): return "The file could not be read: \(why)"
        case .unsupported(let what): return "This kind of file is not supported yet: \(what)"
        case .empty: return "The file contains no notes."
        }
    }
}
