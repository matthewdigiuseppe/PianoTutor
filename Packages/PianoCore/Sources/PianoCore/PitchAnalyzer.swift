import Foundation

/// What one short slice of audio contains, in terms of piano keys.
public struct PitchFrame: Sendable {
    public static let lowestPitch = 21   // A0
    public static let highestPitch = 108 // C8
    public static let pitchCount = highestPitch - lowestPitch + 1

    struct Peak: Sendable {
        var frequency: Double
        var magnitude: Float
    }

    /// Loudness of the slice (RMS) in dB relative to full scale; silence is very negative.
    public var level: Float
    /// Spectral peaks, ascending in frequency.
    var peaks: [Peak] = []
    /// Width of one analysis bin in Hz.
    var resolution: Double = 10
    /// Per key: true when the spectrum has this note's overtone series.
    var comb: [Bool]
    /// Per key: strength of that series (0 when `comb` is false). Only comparable within a recording.
    var strength: [Float]
    /// Per key: size of the peak at the note's own frequency (0 if there is none).
    var fundamental: [Float]
    /// Per key, for partials 1...5: size of the spectral peak at that partial (0 if none). Flat, 5 per key.
    /// A jump in one of these is a new key stroke.
    var matched: [Float]

    public static let silent = PitchFrame(level: -120,
                                          comb: Array(repeating: false, count: pitchCount),
                                          strength: Array(repeating: 0, count: pitchCount),
                                          fundamental: Array(repeating: 0, count: pitchCount),
                                          matched: Array(repeating: 0, count: pitchCount * 5))

    private static func index(_ pitch: Int) -> Int? {
        (lowestPitch...highestPitch).contains(pitch) ? pitch - lowestPitch : nil
    }

    static func frequency(of pitch: Int) -> Double {
        440.0 * pow(2.0, Double(pitch - 69) / 12.0)
    }

    /// Frequency of partial `h` of a piano string. Strings are slightly stiff, so overtones run sharp.
    static func partial(_ h: Int, of f0: Double) -> Double {
        Double(h) * f0 * (1.0 + 0.0002 * Double(h * h))
    }

    func tolerance(at frequency: Double, partial h: Int) -> Double {
        let cents = 30.0 + 6.0 * Double(min(h, 6))
        return max(frequency * (pow(2.0, cents / 1200.0) - 1.0), 0.45 * resolution)
    }

    /// The overtone series of `pitch` is in the spectrum, including its own fundamental (deep bass
    /// notes, whose fundamental is weak on any piano, are excused from that).
    /// A lower note can also cause this; use `accepts` or `detected` to rule that out.
    public func hasPattern(_ pitch: Int) -> Bool {
        guard let i = Self.index(pitch), comb[i] else { return false }
        return pitch < 45 || fundamental[i] > 0
    }

    public func strength(of pitch: Int) -> Float {
        Self.index(pitch).map { strength[$0] } ?? 0
    }

    /// Size of the spectral peak at partial `h` (1...5) of `pitch`; 0 when there is no peak there.
    /// Only a peak counts: energy spilling over from a neighbouring key does not.
    public func energy(of pitch: Int, partial h: Int) -> Float {
        guard let i = Self.index(pitch), (1...5).contains(h) else { return 0 }
        return matched[i * 5 + h - 1]
    }

    /// Whether partial `h` of `pitch` falls on a partial of one of `others`.
    func isShared(partial h: Int, of pitch: Int, with others: Set<Int>) -> Bool {
        let frequency = Self.partial(h, of: Self.frequency(of: pitch))
        return others.contains { $0 != pitch && isPartial(frequency, of: $0) }
    }

    /// The partial (1...3) that best shows a new stroke of `pitch` while `others` are sounding:
    /// the lowest one that none of the others also produce. Deep bass prefers its second partial.
    public func tellingPartial(of pitch: Int, among others: Set<Int>) -> Int {
        let order = pitch < 45 ? [2, 3, 1] : [1, 2, 3]
        return order.first { !isShared(partial: $0, of: pitch, with: others) } ?? order[0]
    }

    /// Semitone distances at which a lower note has an overtone on this note (octave, twelfth, ...).
    static let overtoneOffsets = [12, 19, 24, 28, 31, 34, 36, 38, 40]

    /// Whether `pitch` counts as played, given the notes that are supposed to sound with it.
    ///
    /// It is refused when the spectrum is better explained by a lower note that should not be
    /// sounding: that lower note would leave overtones which none of the expected notes account for.
    /// Lenient by design: when the lower note is itself expected (octaves in both hands), the upper
    /// one cannot be told apart from its overtones and is accepted.
    public func accepts(_ pitch: Int, alongside allowed: Set<Int>) -> Bool {
        guard hasPattern(pitch), let index = Self.index(pitch) else { return false }
        let reference = max(fundamental[index], strength[index] * 0.3)

        // The note needs evidence of its own: a partial that the other expected notes do not also
        // produce. (If every partial is shared, as with an octave above an expected note, there is
        // nothing to check and it passes.)
        let own = (1...5).filter { !isShared(partial: $0, of: pitch, with: allowed) }
        if !own.isEmpty && !own.contains(where: { matched[index * 5 + $0 - 1] > 0 }) { return false }
        if own.isEmpty {
            // Nothing of its own to check. At least refuse it when a neighbouring key is clearly
            // sounding instead: the player most likely hit the wrong one.
            for neighbour in [pitch - 2, pitch - 1, pitch + 1, pitch + 2] where !allowed.contains(neighbour) {
                if hasPattern(neighbour), let n = Self.index(neighbour), fundamental[n] >= 0.3 * reference {
                    return false
                }
            }
        }

        var explaining = allowed
        explaining.insert(pitch)
        let unexplained = peaks.filter { peak in
            !explaining.contains { isPartial(peak.frequency, of: $0) }
        }
        guard !unexplained.isEmpty else { return true }

        for offset in Self.overtoneOffsets {
            let lower = pitch - offset
            guard lower >= Self.lowestPitch, !allowed.contains(lower) else { continue }
            let f0 = Self.frequency(of: lower)
            var evidence = 0
            var lowPartialSeen = lower < 40   // deep bass shows little at its first partials
            for h in 1...6 {
                let target = Self.partial(h, of: f0)
                let reach = tolerance(at: target, partial: h)
                let found = unexplained.contains {
                    abs($0.frequency - target) <= reach && $0.magnitude >= 0.12 * reference
                }
                if found {
                    evidence += 1
                    if h <= 2 { lowPartialSeen = true }
                }
            }
            // A real lower note leaves at least two stray overtones, one of them its first or second.
            guard lowPartialSeen else { continue }
            if evidence >= 2 { return false }
        }
        return true
    }

    /// Whether `frequency` lies on one of the first twelve partials of `pitch`. Deliberately tighter
    /// than the matching tolerance: with a loose one, a bass note would "explain" almost any peak.
    private func isPartial(_ frequency: Double, of pitch: Int) -> Bool {
        let f0 = Self.frequency(of: pitch)
        let h = Int((frequency / f0).rounded())
        guard h >= 1, h <= 12 else { return false }
        let target = Self.partial(h, of: f0)
        let reach = max(target * (pow(2.0, 35.0 / 1200.0) - 1.0), 0.45 * resolution)
        return abs(frequency - target) <= reach
    }

    /// Best guess at the keys being played, lowest first, without knowing what is expected.
    /// A note that sits on an overtone of a lower detected note is left out, so octaves and twelfths
    /// played together show only the lower key.
    public var detected: [Int] {
        let loudest = strength.max() ?? 0
        var found: [Int] = []
        for pitch in 36...Self.highestPitch {   // below C2 the analysis cannot separate neighbouring keys
            guard hasPattern(pitch), let i = Self.index(pitch), fundamental[i] > 0 || pitch < 40,
                  strength[i] > 0.06 * loudest else { continue }
            if found.contains(where: { Self.overtoneOffsets.contains(pitch - $0) }) { continue }
            found.append(pitch)
        }
        return found
    }
}

/// Turns audio into `PitchFrame`s. It does not try to transcribe freely; it measures, for each piano
/// key, whether that note's overtone series is present, which is what a score-following app needs.
public final class PitchAnalyzer {
    public let sampleRate: Double
    public let frameSize: Int

    /// Below this level (dBFS) a frame is treated as silence.
    public var silenceLevel: Float = -52

    private let fft: FFT
    private let window: [Float]

    public init(sampleRate: Double, frameSize: Int = 4096) {
        precondition(frameSize >= 1024 && frameSize & (frameSize - 1) == 0, "frame size must be a power of two")
        self.sampleRate = sampleRate
        self.frameSize = frameSize
        fft = FFT(size: frameSize)
        window = (0..<frameSize).map { 0.5 - 0.5 * Float(cos(2.0 * Double.pi * Double($0) / Double(frameSize))) }
    }

    /// `samples` must hold at least `frameSize` values; the last `frameSize` are analysed.
    public func analyze(_ samples: [Float]) -> PitchFrame {
        guard samples.count >= frameSize else { return .silent }
        let start = samples.count - frameSize

        var energy: Float = 0
        var windowed = [Float](repeating: 0, count: frameSize)
        for i in 0..<frameSize {
            let value = samples[start + i]
            energy += value * value
            windowed[i] = value * window[i]
        }
        var frame = PitchFrame.silent
        frame.level = 10 * log10(max(energy / Float(frameSize), 1e-12))
        frame.resolution = sampleRate / Double(frameSize)
        guard frame.level > silenceLevel else { return frame }

        let magnitudes = fft.magnitudes(windowed)
        frame.peaks = findPeaks(magnitudes)

        for index in 0..<PitchFrame.pitchCount {
            let pitch = PitchFrame.lowestPitch + index
            let f0 = PitchFrame.frequency(of: pitch)

            guard !frame.peaks.isEmpty else { continue }

            // Partials 1...5, as far as they stay in the analysed band.
            var amplitudes: [Float] = []
            for h in 1...5 {
                let target = PitchFrame.partial(h, of: f0)
                if target > 9000 { break }
                amplitudes.append(strongestPeak(frame.peaks, near: target, within: frame.tolerance(at: target, partial: h)))
            }
            guard amplitudes.count >= 2 else { continue }
            frame.fundamental[index] = amplitudes[0]
            for (h, amplitude) in amplitudes.enumerated() { frame.matched[index * 5 + h] = amplitude }

            // Bass notes sit closer together than the analysis can resolve, so they need more proof.
            let matched = amplitudes.filter { $0 > 0 }.count
            let needed = amplitudes.count < 4 ? 2 : (pitch < 48 ? 4 : 3)
            guard matched >= needed else { continue }

            // The fundamental or the third partial must be there. Without this, a note an octave
            // higher (which has only the even partials) would pass for this one.
            let odd = max(amplitudes[0], amplitudes.count >= 3 ? amplitudes[2] : 0)
            guard odd > 0.05 * (amplitudes.max() ?? 0) else { continue }

            frame.comb[index] = true
            var total: Float = 0
            for (h, amplitude) in amplitudes.enumerated() {
                total += amplitude / Float(h + 1).squareRoot()
            }
            frame.strength[index] = total
        }
        return frame
    }

    private func findPeaks(_ magnitudes: [Float]) -> [PitchFrame.Peak] {
        let binWidth = sampleRate / Double(frameSize)
        let lowBin = max(2, Int(50.0 / binWidth))
        let highBin = min(magnitudes.count - 2, Int(9500.0 / binWidth))
        guard highBin > lowBin + 8 else { return [] }

        // Noise floor: the median magnitude in the band.
        var sample: [Float] = []
        sample.reserveCapacity((highBin - lowBin) / 2 + 1)
        var maximum: Float = 0
        var k = lowBin
        while k <= highBin {
            sample.append(magnitudes[k])
            k += 2
        }
        for bin in lowBin...highBin { maximum = max(maximum, magnitudes[bin]) }
        guard maximum > 0 else { return [] }
        sample.sort()
        let threshold = max(maximum * 0.02, sample[sample.count / 2] * 5)

        var peaks: [PitchFrame.Peak] = []
        for bin in lowBin...highBin {
            let value = magnitudes[bin]
            guard value > threshold, value > magnitudes[bin - 1], value >= magnitudes[bin + 1] else { continue }
            // Parabolic interpolation on log magnitudes for a finer frequency estimate.
            let a = log(max(magnitudes[bin - 1], 1e-12))
            let b = log(value)
            let c = log(max(magnitudes[bin + 1], 1e-12))
            let denominator = a - 2 * b + c
            let offset = denominator == 0 ? 0 : Double(0.5 * (a - c) / denominator)
            peaks.append(.init(frequency: (Double(bin) + max(-0.5, min(0.5, offset))) * binWidth, magnitude: value))
        }
        return peaks
    }

    private func strongestPeak(_ peaks: [PitchFrame.Peak], near target: Double, within tolerance: Double) -> Float {
        // Peaks are in ascending frequency; binary-search the first candidate.
        var low = 0
        var high = peaks.count
        let lowerBound = target - tolerance
        while low < high {
            let mid = (low + high) / 2
            if peaks[mid].frequency < lowerBound { low = mid + 1 } else { high = mid }
        }
        var best: Float = 0
        var i = low
        while i < peaks.count && peaks[i].frequency <= target + tolerance {
            best = max(best, peaks[i].magnitude)
            i += 1
        }
        return best
    }
}

/// A plain radix-2 FFT. Small and dependency-free so the analyser also runs in the Linux test suite.
struct FFT {
    let size: Int
    private let cosTable: [Float]
    private let sinTable: [Float]
    private let reversed: [Int]

    init(size: Int) {
        self.size = size
        var bits = 0
        while (1 << bits) < size { bits += 1 }
        cosTable = (0..<size / 2).map { Float(cos(2.0 * Double.pi * Double($0) / Double(size))) }
        sinTable = (0..<size / 2).map { Float(sin(2.0 * Double.pi * Double($0) / Double(size))) }
        reversed = (0..<size).map { index in
            var value = index
            var result = 0
            for _ in 0..<bits {
                result = (result << 1) | (value & 1)
                value >>= 1
            }
            return result
        }
    }

    /// Magnitudes of the first `size / 2` bins of a real signal.
    func magnitudes(_ input: [Float]) -> [Float] {
        var real = [Float](repeating: 0, count: size)
        var imaginary = [Float](repeating: 0, count: size)
        for i in 0..<size { real[reversed[i]] = input[i] }

        var length = 2
        while length <= size {
            let half = length / 2
            let step = size / length
            var blockStart = 0
            while blockStart < size {
                var tableIndex = 0
                for j in 0..<half {
                    let wr = cosTable[tableIndex]
                    let wi = -sinTable[tableIndex]
                    let a = blockStart + j
                    let b = a + half
                    let tr = real[b] * wr - imaginary[b] * wi
                    let ti = real[b] * wi + imaginary[b] * wr
                    real[b] = real[a] - tr
                    imaginary[b] = imaginary[a] - ti
                    real[a] += tr
                    imaginary[a] += ti
                    tableIndex += step
                }
                blockStart += length
            }
            length <<= 1
        }

        var result = [Float](repeating: 0, count: size / 2)
        for i in 0..<size / 2 {
            result[i] = (real[i] * real[i] + imaginary[i] * imaginary[i]).squareRoot()
        }
        return result
    }
}
