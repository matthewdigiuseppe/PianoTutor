import Foundation

/// Geometry of an on-screen keyboard, in units of one white-key width.
/// Shared by the keyboard and the falling-notes view so their columns line up.
public struct KeyboardLayout: Sendable, Equatable {
    /// MIDI number of the first key (always a C).
    public let lowest: Int
    /// MIDI number of the last key (always a B).
    public let highest: Int

    /// Whole octaves that cover `range`, widened to at least `minimumOctaves`.
    public init(covering range: ClosedRange<Int>?, minimumOctaves: Int = 3) {
        let range = range ?? 60...71
        var low = max(0, range.lowerBound / 12) * 12
        var high = min(127, range.upperBound) / 12 * 12 + 11
        while (high - low + 1) / 12 < minimumOctaves {
            // Grow downward first (the left hand usually needs the room), then upward.
            if low >= 24 && ((high - low + 1) / 12) % 2 == 1 || high + 12 > 119 {
                low -= 12
            } else {
                high += 12
            }
            if low < 0 { low = 0; high += 12 }
        }
        lowest = low
        highest = min(high, 119)
    }

    public static func isBlack(_ pitch: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(((pitch % 12) + 12) % 12)
    }

    public static func name(of pitch: Int, withOctave: Bool = false) -> String {
        let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]
        let name = names[((pitch % 12) + 12) % 12]
        return withOctave ? "\(name)\(pitch / 12 - 1)" : name
    }

    public var pitches: ClosedRange<Int> { lowest...highest }
    public var whitePitches: [Int] { pitches.filter { !Self.isBlack($0) } }
    public var blackPitches: [Int] { pitches.filter { Self.isBlack($0) } }
    public var whiteKeyCount: Int { (highest - lowest + 1) / 12 * 7 }

    /// Left edge and width of a key, in white-key widths. Nil when the pitch is off the keyboard.
    public func frame(for pitch: Int) -> (x: Double, width: Double)? {
        guard pitches.contains(pitch) else { return nil }
        let whitesBefore = (lowest..<pitch).reduce(0) { $0 + (Self.isBlack($1) ? 0 : 1) }
        if Self.isBlack(pitch) {
            return (Double(whitesBefore) - 0.3, 0.6)
        }
        return (Double(whitesBefore), 1.0)
    }
}
