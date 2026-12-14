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
    var soundRight = true
    var soundLeft = true

    @ObservationIgnored private let synth = PianoSynth()
    @ObservationIgnored private let tempoMap: TempoMap
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?
    @ObservationIgnored private var nextIndex = 0
    /// Sounding pitches and the beat at which each should stop.
    @ObservationIgnored private var sounding: [Int: Double] = [:]
    @ObservationIgnored private var lastTraceTime: CFTimeInterval = 0

    init(score: Score) {
        self.score = score
        let lead = min(score.bars.first?.timeSignature.quarterLength ?? 4, 4)
        self.leadIn = lead
        self.tempoMap = score.tempoMap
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

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard !isPlaying else { return }
        if beat >= endBeat { seek(to: -leadIn) }
        synth.start()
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
        let newBeat = beat + elapsed * currentBPM / 60.0

        // Release before triggering so a repeated note is re-struck cleanly.
        for (pitch, end) in sounding where end <= newBeat {
            synth.noteOff(pitch)
            sounding[pitch] = nil
        }
        let notes = score.notes
        while nextIndex < notes.count, notes[nextIndex].onset <= newBeat {
            let note = notes[nextIndex]
            nextIndex += 1
            guard note.hand == .right ? soundRight : soundLeft else { continue }
            if sounding[note.pitch] != nil { synth.noteOff(note.pitch) }
            synth.noteOn(note.pitch, velocity: note.velocity)
            sounding[note.pitch] = note.end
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
