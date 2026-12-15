import AVFoundation

/// Plays notes through AVAudioUnitSampler. If a sound font named Piano.sf2 is in the app bundle it is
/// used; otherwise the sampler's built-in tone (a plain sine-like sound) plays, which is enough to
/// hear the piece.
final class PianoSynth {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var loadedSoundFont = false

    init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
    }

    func start() {
        guard !engine.isRunning, !LaunchOptions.mute else { return }
        let output = engine.outputNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0, output.channelCount > 0 else {
            print("PianoTutor: no audio output available; playing silently")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            try engine.start()
            loadSoundFontIfBundled()
        } catch {
            print("PianoTutor: audio could not start: \(error)")
        }
    }

    /// Stops the engine so the next `start()` sets the audio session up again for playback
    /// (the microphone mode uses a different session setting).
    func reset() {
        allNotesOff()
        engine.stop()
    }

    func stop() {
        allNotesOff()
        engine.pause()
    }

    func noteOn(_ pitch: Int, velocity: Int) {
        guard engine.isRunning, (0...127).contains(pitch) else { return }
        sampler.startNote(UInt8(pitch), withVelocity: UInt8(max(1, min(127, velocity))), onChannel: 0)
    }

    func noteOff(_ pitch: Int) {
        guard (0...127).contains(pitch) else { return }
        sampler.stopNote(UInt8(pitch), onChannel: 0)
    }

    func allNotesOff() {
        for pitch in 0...127 {
            sampler.stopNote(UInt8(pitch), onChannel: 0)
        }
    }

    private func loadSoundFontIfBundled() {
        guard !loadedSoundFont, let url = Bundle.main.url(forResource: "Piano", withExtension: "sf2") else { return }
        do {
            try sampler.loadSoundBankInstrument(at: url, program: 0,
                                                bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                                                bankLSB: UInt8(kAUSampler_DefaultBankLSB))
            loadedSoundFont = true
        } catch {
            print("PianoTutor: could not load Piano.sf2: \(error)")
        }
    }
}
