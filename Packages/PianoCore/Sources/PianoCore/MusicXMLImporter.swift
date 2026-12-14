import Foundation

/// Reads an uncompressed MusicXML (`score-partwise`) document into a `Score`.
///
/// Scope, deliberately limited for now:
/// - Repeats and voltas are not expanded; the piece is read straight through as written.
/// - Grace notes and cue notes are skipped.
/// - Hands come from staves: in a two-staff part, staff 1 is the right hand and staff 2 the left.
public enum MusicXMLImporter {

    public static func importScore(data: Data, fallbackTitle: String = "Untitled") throws -> Score {
        let root = try XMLTreeBuilder.parse(data)
        guard root.name == "score-partwise" else {
            if root.name == "score-timewise" { throw ImportError.unsupported("score-timewise MusicXML") }
            throw ImportError.malformed("root element is <\(root.name)>, expected <score-partwise>")
        }

        let rawParts = root.all("part").map(parsePart)
        let selected = selectPianoStaves(rawParts)
        guard !selected.isEmpty else { throw ImportError.empty }

        // Bar lengths: the longest content of any selected part, else the nominal length.
        let partIndices = Array(Set(selected.map(\.part))).sorted()
        let barCount = partIndices.map { rawParts[$0].measures.count }.max() ?? 0
        var bars: [Bar] = []
        var start = 0.0
        var lastTime = TimeSignature.common
        for i in 0..<barCount {
            var length = 0.0
            var number = String(i + 1)
            for p in partIndices where i < rawParts[p].measures.count {
                let measure = rawParts[p].measures[i]
                length = max(length, measure.length)
                lastTime = measure.time
                if p == partIndices[0] { number = measure.number }
            }
            if length <= 1e-9 { length = lastTime.quarterLength }
            bars.append(Bar(index: i, number: number, start: start, length: length, timeSignature: lastTime))
            start += length
        }

        // Notes, with ties merged.
        var notes: [Note] = []
        for p in partIndices {
            let handForStaff = Dictionary(uniqueKeysWithValues: selected.filter { $0.part == p }.map { ($0.staff, $0.hand) })
            var openTies: [Int: Int] = [:] // pitch -> index into notes
            for (i, measure) in rawParts[p].measures.enumerated() {
                for raw in measure.notes {
                    guard let hand = handForStaff[raw.staff] else { continue }
                    let onset = bars[i].start + raw.offset
                    if raw.tieStop, let open = openTies[raw.pitch], abs(notes[open].end - onset) < 1e-3 {
                        notes[open].duration += raw.duration
                        if !raw.tieStart { openTies[raw.pitch] = nil }
                        continue
                    }
                    guard raw.duration > 1e-9 else { continue }
                    notes.append(Note(id: 0, pitch: raw.pitch, onset: onset, duration: raw.duration, hand: hand, bar: i, velocity: 80))
                    if raw.tieStart { openTies[raw.pitch] = notes.count - 1 } else { openTies[raw.pitch] = nil }
                }
            }
        }
        guard !notes.isEmpty else { throw ImportError.empty }
        notes.sort { ($0.onset, $0.pitch) < ($1.onset, $1.pitch) }
        notes = notes.enumerated().map { index, note in
            Note(id: index, pitch: note.pitch, onset: (note.onset * 1_000_000).rounded() / 1_000_000,
                 duration: note.duration, hand: note.hand, bar: note.bar, velocity: note.velocity)
        }

        // Tempo marks from every part (they are usually attached to the first).
        var tempos: [TempoEvent] = []
        for part in rawParts {
            for (i, measure) in part.measures.enumerated() where i < bars.count {
                for (offset, bpm) in measure.tempos {
                    tempos.append(TempoEvent(beat: bars[i].start + offset, bpm: bpm))
                }
            }
        }
        tempos.sort { $0.beat < $1.beat }
        var deduplicated: [TempoEvent] = []
        for event in tempos where deduplicated.last?.beat != event.beat { deduplicated.append(event) }
        if deduplicated.isEmpty || deduplicated[0].beat > 1e-9 {
            deduplicated.insert(TempoEvent(beat: 0, bpm: deduplicated.first?.bpm ?? 120), at: 0)
        }

        let keyFifths = partIndices.compactMap { rawParts[$0].firstKey }.first ?? 0
        return Score(title: title(from: root) ?? fallbackTitle,
                     composer: composer(from: root) ?? "",
                     notes: notes, bars: bars, tempos: deduplicated, keyFifths: keyFifths, source: .musicXML)
    }

    // MARK: - Raw parsing

    struct RawNote {
        var pitch: Int
        var offset: Double
        var duration: Double
        var staff: Int
        var tieStart: Bool
        var tieStop: Bool
    }

    struct RawMeasure {
        var number: String
        var length: Double
        var time: TimeSignature
        var notes: [RawNote] = []
        var tempos: [(Double, Double)] = []
    }

    struct RawPart {
        var measures: [RawMeasure] = []
        var staves: Int = 1
        var firstKey: Int?
        var noteCount: Int { measures.reduce(0) { $0 + $1.notes.count } }
    }

    private static let stepSemitones: [String: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]

    private static func parsePart(_ part: XMLNode) -> RawPart {
        var result = RawPart()
        var divisions = 1.0
        var time = TimeSignature.common

        for measureNode in part.all("measure") {
            var cursor = 0.0
            var maxCursor = 0.0
            var lastOnset = 0.0
            var measure = RawMeasure(number: measureNode.attributes["number"] ?? "", length: 0, time: time)

            for child in measureNode.children {
                switch child.name {
                case "attributes":
                    if let d = child.first("divisions")?.doubleValue, d > 0 { divisions = d }
                    if let s = child.first("staves")?.intValue { result.staves = max(result.staves, s) }
                    if let t = child.first("time"),
                       let beats = t.first("beats")?.intValue, let type = t.first("beat-type")?.intValue,
                       beats > 0, type > 0 {
                        time = TimeSignature(beats: beats, beatType: type)
                        measure.time = time
                    }
                    if result.firstKey == nil, let fifths = child.first(path: ["key", "fifths"])?.intValue {
                        result.firstKey = fifths
                    }

                case "note":
                    if child.first("grace") != nil { continue }
                    let duration = (child.first("duration")?.doubleValue ?? 0) / divisions
                    let isChord = child.first("chord") != nil
                    let onset = isChord ? lastOnset : cursor
                    if !isChord {
                        lastOnset = cursor
                        cursor += duration
                        maxCursor = max(maxCursor, cursor)
                    }
                    if child.first("rest") != nil || child.first("cue") != nil { continue }
                    guard let pitchNode = child.first("pitch"),
                          let step = pitchNode.first("step")?.trimmedText.uppercased(),
                          let semitone = stepSemitones[step],
                          let octave = pitchNode.first("octave")?.intValue else { continue }
                    let alter = pitchNode.first("alter")?.doubleValue ?? 0
                    let pitch = 12 * (octave + 1) + semitone + Int(alter.rounded())
                    guard (0...127).contains(pitch) else { continue }
                    let staff = child.first("staff")?.intValue ?? 1
                    result.staves = max(result.staves, staff)
                    let tieTypes = child.all("tie").compactMap { $0.attributes["type"] }
                    measure.notes.append(RawNote(pitch: pitch, offset: onset, duration: duration, staff: staff,
                                                 tieStart: tieTypes.contains("start"), tieStop: tieTypes.contains("stop")))

                case "backup":
                    cursor = max(0, cursor - (child.first("duration")?.doubleValue ?? 0) / divisions)

                case "forward":
                    cursor += (child.first("duration")?.doubleValue ?? 0) / divisions
                    maxCursor = max(maxCursor, cursor)

                case "direction":
                    if let bpm = tempo(fromDirection: child) { measure.tempos.append((cursor, bpm)) }

                case "sound":
                    if let bpm = child.attributes["tempo"].flatMap(Double.init), bpm > 0 {
                        measure.tempos.append((cursor, bpm))
                    }

                default:
                    break
                }
            }
            measure.length = maxCursor
            result.measures.append(measure)
        }
        return result
    }

    private static func tempo(fromDirection direction: XMLNode) -> Double? {
        if let bpm = direction.first("sound")?.attributes["tempo"].flatMap(Double.init), bpm > 0 {
            return bpm
        }
        for type in direction.all("direction-type") {
            guard let metronome = type.first("metronome"),
                  let perMinute = metronome.first("per-minute")?.trimmedText,
                  let value = Double(perMinute.filter { "0123456789.".contains($0) }), value > 0 else { continue }
            let unit = metronome.first("beat-unit")?.trimmedText ?? "quarter"
            var quarters: Double
            switch unit {
            case "whole": quarters = 4
            case "half": quarters = 2
            case "eighth": quarters = 0.5
            case "16th": quarters = 0.25
            default: quarters = 1
            }
            if metronome.first("beat-unit-dot") != nil { quarters *= 1.5 }
            return value * quarters
        }
        return nil
    }

    // MARK: - Choosing the piano staves

    struct StaffChoice {
        var part: Int
        var staff: Int
        var hand: Hand
    }

    /// Picks which staves are the piano and which hand each one is.
    /// 1. A part with two or more staves is the piano: staff 1 right, the rest left.
    /// 2. Otherwise, two or more single-staff parts: the first is right, the second left.
    /// 3. Otherwise a single staff: everything is the right hand.
    static func selectPianoStaves(_ parts: [RawPart]) -> [StaffChoice] {
        let candidates = parts.enumerated().filter { $0.element.noteCount > 0 }
        if let grand = candidates.first(where: { $0.element.staves >= 2 }) {
            return (1...grand.element.staves).map { staff in
                StaffChoice(part: grand.offset, staff: staff, hand: staff == 1 ? .right : .left)
            }
        }
        if candidates.count >= 2 {
            return [StaffChoice(part: candidates[0].offset, staff: 1, hand: .right),
                    StaffChoice(part: candidates[1].offset, staff: 1, hand: .left)]
        }
        if let only = candidates.first {
            return [StaffChoice(part: only.offset, staff: 1, hand: .right)]
        }
        return []
    }

    // MARK: - Metadata

    private static func title(from root: XMLNode) -> String? {
        let candidates = [root.first(path: ["work", "work-title"])?.trimmedText,
                          root.first("movement-title")?.trimmedText,
                          root.first(path: ["credit", "credit-words"])?.trimmedText]
        return candidates.compactMap { $0 }.first { !$0.isEmpty }
    }

    private static func composer(from root: XMLNode) -> String? {
        let creators = root.first("identification")?.all("creator") ?? []
        let composer = creators.first { $0.attributes["type"] == "composer" } ?? creators.first
        guard let text = composer?.trimmedText, !text.isEmpty else { return nil }
        return text
    }
}
