import Foundation

/// Wait mode: the playhead runs up to the next notes and stops there until they are heard.
///
/// The tracker knows which notes come next, so it only has to confirm them. It is deliberately
/// forgiving: extra notes are ignored, and playing slightly early counts.
public struct WaitTracker: Sendable {

    /// Notes that start together.
    public struct Step: Sendable, Equatable {
        public let onset: Double
        /// The keys to strike.
        public let pitches: [Int]
        /// Other keys the score has sounding around this moment (held or just released, either hand).
        /// Their overtones are in the air, so they must not count as evidence of a wrong note.
        public let context: Set<Int>

        public init(onset: Double, pitches: [Int], context: Set<Int> = []) {
            self.onset = onset
            self.pitches = pitches
            self.context = context
        }
    }

    public let steps: [Step]
    /// Index of the step the player has to play next.
    public private(set) var nextIndex = 0
    /// How many beats before a step's onset its notes are already accepted.
    public var earlyWindow = 0.75
    /// A note must be heard in this many analysed frames in a row.
    public var framesToConfirm = 2

    /// Keys used to confirm an earlier step. They do not count again until they are struck again:
    /// their own energy has to fall off and then jump back up. A note that is simply held, or still
    /// ringing, never does that.
    private var spent: [Int: SpentNote] = [:]
    private var streak: [Int: Int] = [:]

    private struct SpentNote: Sendable {
        /// One tracker per partial 1...3: highest energy since the note was used (nil right after a
        /// skip), lowest energy since that peak, and whether a new stroke has been seen.
        var peak: [Float?] = [nil, nil, nil]
        var floor: [Float] = [0, 0, 0]
        var struckAgain = [false, false, false]
    }

    public init(score: Score, hands: Set<Hand> = [.left, .right]) {
        var onsets: [(onset: Double, pitches: Set<Int>)] = []
        for note in score.notes where hands.contains(note.hand) {
            if let last = onsets.last, note.onset - last.onset <= 1e-4 {
                onsets[onsets.count - 1].pitches.insert(note.pitch)
            } else {
                onsets.append((note.onset, [note.pitch]))
            }
        }
        steps = onsets.map { group in
            // Everything the score has sounding from one beat before this step up to the step itself.
            let around = score.notes.filter { $0.onset <= group.onset + 1e-4 && $0.end >= group.onset - 1.0 }
            return Step(onset: group.onset, pitches: group.pitches.sorted(),
                        context: Set(around.map(\.pitch)).subtracting(group.pitches))
        }
    }

    public var pendingStep: Step? {
        nextIndex < steps.count ? steps[nextIndex] : nil
    }

    public var isFinished: Bool { nextIndex >= steps.count }

    /// Moves to the first step at or after `beat` and forgets what was heard.
    public mutating func seek(to beat: Double) {
        var low = 0
        var high = steps.count
        while low < high {
            let mid = (low + high) / 2
            if steps[mid].onset < beat - 1e-6 { low = mid + 1 } else { high = mid }
        }
        nextIndex = low
        spent.removeAll()
        streak.removeAll()
    }

    /// The playhead may not pass the pending step: returns `proposed`, held back to that step's onset.
    public func hold(_ proposed: Double) -> Double {
        guard let pending = pendingStep else { return proposed }
        return min(proposed, pending.onset)
    }

    /// Skips the pending step without it being heard (the "Skip" button).
    public mutating func skip() {
        guard let pending = pendingStep else { return }
        for pitch in pending.pitches {
            spent[pitch] = SpentNote()
        }
        streak.removeAll()
        nextIndex += 1
    }

    /// Feeds one analysed frame. Returns how many steps were confirmed (usually 0 or 1).
    @discardableResult
    public mutating func hear(_ frame: PitchFrame, playhead: Double) -> Int {
        refreshSpentNotes(with: frame)

        guard let pending = pendingStep, playhead >= pending.onset - earlyWindow else {
            streak.removeAll()
            return 0
        }

        let expected = pending.context.union(pending.pitches)
        var allHeard = true
        for pitch in pending.pitches {
            // A key used for an earlier step must show a new stroke on a partial of its own.
            let telling = frame.tellingPartial(of: pitch, among: expected)
            let available = spent[pitch].map { $0.struckAgain[telling - 1] } ?? true
            if available && frame.accepts(pitch, alongside: expected) {
                streak[pitch, default: 0] += 1
            } else {
                streak[pitch] = 0
            }
            if streak[pitch, default: 0] < framesToConfirm { allHeard = false }
        }
        guard allHeard else { return 0 }

        for pitch in pending.pitches {
            var note = SpentNote()
            for h in 1...3 {
                let energy = frame.energy(of: pitch, partial: h)
                note.peak[h - 1] = energy
                note.floor[h - 1] = energy
            }
            spent[pitch] = note
        }
        streak.removeAll()
        nextIndex += 1
        return 1
    }

    private mutating func refreshSpentNotes(with frame: PitchFrame) {
        for (pitch, old) in spent {
            var note = old
            for h in 1...3 {
                let energy = frame.energy(of: pitch, partial: h)
                guard let peak = note.peak[h - 1] else {
                    // Skipped: start tracking from whatever is sounding now.
                    note.peak[h - 1] = energy
                    note.floor[h - 1] = energy
                    continue
                }
                let floor = note.floor[h - 1]
                if floor < 0.7 * peak && energy >= 1.5 * floor && energy >= 0.35 * peak {
                    note.struckAgain[h - 1] = true     // fell off, then jumped back to a real level
                } else if energy > peak {
                    note.peak[h - 1] = energy          // still swelling after the stroke
                    note.floor[h - 1] = energy
                } else {
                    note.floor[h - 1] = min(floor, energy)
                }
            }
            spent[pitch] = note
        }
    }
}
