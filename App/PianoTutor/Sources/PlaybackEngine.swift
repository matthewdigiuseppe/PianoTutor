import Foundation
import Observation
import QuartzCore
import PianoCore

/// Moves the playhead through a score and sounds its notes.
/// The playhead is in quarter-note beats; it starts one bar before the music so the first notes
/// have time to fall.
@Observable
final class PlaybackEngine {
    let score: Score
    /// How far before beat 0 the playhead starts.
    let leadIn: Double

    private(set) var beat: Double = 0
    private(set) var isPlaying = false
    /// 1.0 is the tempo written in the score.
    var tempoScale: Double = 1.0
    var handMode: HandMode = .both

    enum PlayMode: String {
        /// The app plays the piece.
        case listen
        /// The player plays; the app listens and waits at each note.
        case myTurn
    }

    private(set) var playMode: PlayMode = .listen
    /// True while the playhead stands still, waiting for the player's next notes.
    private(set) var isWaiting = false
    /// Goes up by one each time playback reaches the end of the piece.
    private(set) var finishedCount = 0

    enum HandMode: String, CaseIterable {
        case both, right, left

        /// The hand that is switched off, if any.
        var quietHand: Hand? {
            switch self {
            case .both: return nil
            case .right: return .left
            case .left: return .right
            }
        }
    }

    static let speedSteps: [Double] = [0.4, 0.5, 0.6, 0.75, 0.9, 1.0, 1.15, 1.3]

    @ObservationIgnored private let synth = PianoSynth()
    @ObservationIgnored private let tempoMap: TempoMap
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?
    @ObservationIgnored private var nextIndex = 0
    /// Sounding pitches and the beat at which each should stop.
    @ObservationIgnored private var sounding: [Int: Double] = [:]
    @ObservationIgnored private var lastTraceTime: CFTimeInterval = 0
    @ObservationIgnored private var tracker: WaitTracker
    @ObservationIgnored private var trackerHands: Set<Hand> = [.left, .right]

    init(score: Score) {
        self.score = score
        let lead = min(score.bars.first?.timeSignature.quarterLength ?? 4, 4)
        self.leadIn = lead
        self.tempoMap = score.tempoMap
        self.tracker = WaitTracker(score: score)
        self.beat = -lead
    }

    deinit {
        link?.invalidate()
    }

    var endBeat: Double { score.totalBeats }
    var scoreBPM: Double { tempoMap.bpm(atBeat: max(beat, 0)) }
    var currentBPM: Double { scoreBPM * tempoScale }
    var currentBarIndex: Int { score.barIndex(at: max(beat, 0)) }
    /// Bar number as printed in the score (a pickup bar is 0).
    var currentBarNumber: String {
        let bars = score.bars
        guard !bars.isEmpty else { return "" }
        return bars[min(currentBarIndex, bars.count - 1)].number
    }

    private var speedIndex: Int {
        var best = 0
        for (index, step) in Self.speedSteps.enumerated()
        where abs(step - tempoScale) < abs(Self.speedSteps[best] - tempoScale) {
            best = index
        }
        return best
    }

    var canGoSlower: Bool { speedIndex > 0 }
    var canGoFaster: Bool { speedIndex < Self.speedSteps.count - 1 }

    func slower() {
        tempoScale = Self.speedSteps[max(speedIndex - 1, 0)]
    }

    func faster() {
        tempoScale = Self.speedSteps[min(speedIndex + 1, Self.speedSteps.count - 1)]
    }

    var speedLabel: String {
        abs(tempoScale - 1) < 0.001 ? "Normal speed" : "\(Int((tempoScale * 100).rounded()))% speed"
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard !isPlaying else { return }
        if beat >= endBeat { seek(to: -leadIn) }
        if playMode == .listen { synth.start() }
        isPlaying = true
        lastTimestamp = nil
        let target = DisplayLinkTarget { [weak self] link in self?.step(link) }
        let newLink = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.fire(_:)))
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    func pause() {
        isPlaying = false
        link?.invalidate()
        link = nil
        silence()
    }

    func restart() {
        seek(to: -leadIn)
    }

    func seek(to newBeat: Double) {
        silence()
        beat = min(max(newBeat, -leadIn), endBeat)
        nextIndex = score.firstNoteIndex(onsetAtLeast: beat)
        lastTimestamp = nil
        tracker.seek(to: beat)
        if isWaiting { isWaiting = false }
    }

    // MARK: - My turn (wait mode)

    func setPlayMode(_ mode: PlayMode) {
        guard mode != playMode else { return }
        pause()
        playMode = mode
        if mode == .listen { synth.reset() }
        seek(to: max(beat, -leadIn))
    }

    private var activeHands: Set<Hand> {
        switch handMode {
        case .both: return [.left, .right]
        case .right: return [.right]
        case .left: return [.left]
        }
    }

    /// The tracker follows the hand switch.
    private func syncTracker() {
        guard trackerHands != activeHands else { return }
        trackerHands = activeHands
        tracker = WaitTracker(score: score, hands: activeHands)
        tracker.seek(to: beat)
    }

    /// One analysed slice of microphone sound.
    func hear(_ frame: PitchFrame) {
        guard playMode == .myTurn, isPlaying else { return }
        syncTracker()
        tracker.hear(frame, playhead: beat)
    }

    /// Moves past the notes being waited for without hearing them.
    func skipStep() {
        guard playMode == .myTurn else { return }
        syncTracker()
        tracker.skip()
    }

    private func silence() {
        for pitch in sounding.keys { synth.noteOff(pitch) }
        sounding.removeAll()
    }

    private func step(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        defer { lastTimestamp = now }
        guard isPlaying, let last = lastTimestamp else { return }
        let elapsed = min(max(now - last, 0), 0.1)
        var newBeat = beat + elapsed * currentBPM / 60.0

        if playMode == .myTurn {
            // Silent: the player makes the sound. The playhead stops at the next notes until heard.
            syncTracker()
            let allowed = tracker.hold(newBeat)
            let waiting = allowed < newBeat - 1e-9
            if waiting != isWaiting { isWaiting = waiting }
            newBeat = allowed
            nextIndex = score.firstNoteIndex(onsetAtLeast: newBeat)
        } else {
            // Release before triggering so a repeated note is re-struck cleanly.
            for (pitch, end) in sounding where end <= newBeat {
                synth.noteOff(pitch)
                sounding[pitch] = nil
            }
            let notes = score.notes
            while nextIndex < notes.count, notes[nextIndex].onset <= newBeat {
                let note = notes[nextIndex]
                nextIndex += 1
                guard note.hand != handMode.quietHand else { continue }
                if sounding[note.pitch] != nil { synth.noteOff(note.pitch) }
                synth.noteOn(note.pitch, velocity: note.velocity)
                sounding[note.pitch] = note.end
            }
        }

        beat = newBeat
        if LaunchOptions.autoplay, now - lastTraceTime >= 1 {
            // Timing trace for the automated simulator run.
            lastTraceTime = now
            print(String(format: "PianoTutor: clock=%.2f beat=%.2f bpm=%.0f", CACurrentMediaTime(), newBeat, currentBPM))
        }
        if newBeat >= endBeat + 1 {
            pause()
            beat = endBeat
            if isWaiting { isWaiting = false }
            finishedCount += 1
        }
    }
}

/// CADisplayLink needs an Objective-C target; this forwards to a closure without a retain cycle.
final class DisplayLinkTarget: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc func fire(_ link: CADisplayLink) {
        handler(link)
    }
}
