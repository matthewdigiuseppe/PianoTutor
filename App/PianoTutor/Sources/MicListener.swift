import AVFoundation
import Observation
import PianoCore

/// Listens to the microphone and reports which piano keys it hears, about forty times a second.
/// Nothing is recorded or stored; each slice of sound is analysed and thrown away.
@Observable
final class MicListener {
    enum State: Equatable {
        case off
        case starting
        case listening
        /// The person said no to the microphone prompt (or turned it off in Settings).
        case denied
        case unavailable(String)
    }

    private(set) var state: State = .off
    /// Loudness in dB relative to full scale (about -60 for a quiet room, near 0 for very loud).
    private(set) var level: Float = -120
    /// Keys heard in the latest slice, lowest first.
    private(set) var heard: [Int] = []

    /// Called on the main thread for every analysed slice.
    @ObservationIgnored var onFrame: ((PitchFrame) -> Void)?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let queue = DispatchQueue(label: "PianoTutor.microphone")
    @ObservationIgnored private var samples: [Float] = []
    private static let hop = 1024

    func start() {
        guard state == .off || state == .denied else { return }
        state = .starting
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.state == .starting else { return }
                if granted {
                    self.beginListening()
                } else {
                    self.state = .denied
                }
            }
        }
    }

    func stop() {
        guard state != .off else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        state = .off
        heard = []
        level = -120
    }

    private func beginListening() {
        do {
            let session = AVAudioSession.sharedInstance()
            // Measurement mode switches off the system's voice processing, which would otherwise
            // treat a piano as background noise and turn it down.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                state = .unavailable("No microphone was found.")
                return
            }
            let analyzer = PitchAnalyzer(sampleRate: format.sampleRate)
            queue.sync { samples.removeAll() }

            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self, let channel = buffer.floatChannelData?[0] else { return }
                let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                self.queue.async { self.analyse(chunk, with: analyzer) }
            }
            engine.prepare()
            try engine.start()
            state = .listening
        } catch {
            state = .unavailable(error.localizedDescription)
        }
    }

    /// Runs on `queue`.
    private func analyse(_ chunk: [Float], with analyzer: PitchAnalyzer) {
        samples.append(contentsOf: chunk)
        var frames: [PitchFrame] = []
        while samples.count >= analyzer.frameSize {
            frames.append(analyzer.analyze(Array(samples[0..<analyzer.frameSize])))
            samples.removeFirst(Self.hop)
        }
        guard let last = frames.last else { return }
        let keys = last.detected
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state == .listening else { return }
            for frame in frames { self.onFrame?(frame) }
            if keys != self.heard { self.heard = keys }
            if abs(last.level - self.level) > 0.5 { self.level = last.level }
        }
    }
}
