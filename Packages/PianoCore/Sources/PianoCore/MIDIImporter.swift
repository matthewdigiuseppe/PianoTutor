import Foundation

/// Reads a Standard MIDI File (format 0 or 1) into a `Score`.
///
/// MIDI files carry no staves, so hands are a best guess:
/// - Track names containing right/upper/treble or left/lower/bass decide when present.
/// - Otherwise, with several note-bearing tracks (or channels), those whose average pitch is at or
///   above the overall average are the right hand.
/// - A single track on a single channel is split at middle C.
public enum MIDIImporter {

    public static func importScore(data: Data, fallbackTitle: String = "Untitled") throws -> Score {
        var reader = ByteReader(bytes: [UInt8](data))
        guard try reader.readTag() == "MThd" else { throw ImportError.malformed("missing MThd header") }
        let headerLength = try reader.readUInt32()
        guard headerLength >= 6 else { throw ImportError.malformed("short MIDI header") }
        let format = try reader.readUInt16()
        let trackCount = try reader.readUInt16()
        let division = try reader.readUInt16()
        try reader.skip(Int(headerLength) - 6)
        guard format <= 1 else { throw ImportError.unsupported("MIDI format \(format)") }
        guard division & 0x8000 == 0, division > 0 else { throw ImportError.unsupported("SMPTE time division") }
        let ppq = Double(division)

        var tracks: [RawTrack] = []
        var tempoTicks: [(Int, Double)] = []
        var timeSignatures: [(Int, TimeSignature)] = []
        for _ in 0..<trackCount {
            guard !reader.isAtEnd else { break }
            let tag = try reader.readTag()
            let length = Int(try reader.readUInt32())
            let end = min(reader.position + length, reader.bytes.count)
            if tag == "MTrk" {
                var trackReader = ByteReader(bytes: Array(reader.bytes[reader.position..<end]))
                tracks.append(try parseTrack(&trackReader, tempos: &tempoTicks, timeSignatures: &timeSignatures))
            }
            reader.position = end
        }

        let noteTracks = tracks.filter { !$0.notes.isEmpty }
        guard !noteTracks.isEmpty else { throw ImportError.empty }

        // Group notes into "voices" whose hand we decide together.
        var groups: [(name: String, notes: [RawNote])] = []
        if noteTracks.count >= 2 {
            groups = noteTracks.map { ($0.name, $0.notes) }
        } else {
            let byChannel = Dictionary(grouping: noteTracks[0].notes, by: \.channel)
            if byChannel.count >= 2 {
                groups = byChannel.keys.sorted().map { ("", byChannel[$0]!) }
            } else {
                groups = [("", noteTracks[0].notes)]
            }
        }

        var notes: [Note] = []
        if groups.count == 1 {
            for raw in groups[0].notes {
                notes.append(makeNote(raw, hand: raw.pitch >= 60 ? .right : .left, ppq: ppq))
            }
        } else {
            let all = groups.flatMap(\.notes)
            let overallMean = Double(all.reduce(0) { $0 + $1.pitch }) / Double(all.count)
            for group in groups {
                let mean = Double(group.notes.reduce(0) { $0 + $1.pitch }) / Double(group.notes.count)
                let hand = handHint(fromName: group.name) ?? (mean >= overallMean ? Hand.right : Hand.left)
                for raw in group.notes { notes.append(makeNote(raw, hand: hand, ppq: ppq)) }
            }
        }

        // Bars from the time signatures.
        let lastBeat = notes.map(\.end).max() ?? 0
        timeSignatures.sort { $0.0 < $1.0 }
        var bars: [Bar] = []
        var start = 0.0
        var signature = TimeSignature.common
        var nextSignature = 0
        while start < lastBeat - 1e-9 || bars.isEmpty {
            while nextSignature < timeSignatures.count, Double(timeSignatures[nextSignature].0) / ppq <= start + 1e-9 {
                signature = timeSignatures[nextSignature].1
                nextSignature += 1
            }
            let length = signature.quarterLength
            bars.append(Bar(index: bars.count, number: String(bars.count + 1), start: start, length: length, timeSignature: signature))
            start += length
        }

        notes.sort { ($0.onset, $0.pitch) < ($1.onset, $1.pitch) }
        var barIndex = 0
        notes = notes.enumerated().map { index, note in
            while barIndex + 1 < bars.count, bars[barIndex + 1].start <= note.onset + 1e-9 { barIndex += 1 }
            return Note(id: index, pitch: note.pitch, onset: note.onset, duration: note.duration,
                        hand: note.hand, bar: barIndex, velocity: note.velocity)
        }

        var tempos = tempoTicks.sorted { $0.0 < $1.0 }.map { TempoEvent(beat: Double($0.0) / ppq, bpm: $0.1) }
        var deduplicated: [TempoEvent] = []
        for event in tempos {
            if deduplicated.last?.beat == event.beat { deduplicated.removeLast() }
            deduplicated.append(event)
        }
        tempos = deduplicated
        if tempos.isEmpty || tempos[0].beat > 1e-9 {
            tempos.insert(TempoEvent(beat: 0, bpm: 120), at: 0)
        }

        let name = tracks.map(\.name).first { !$0.isEmpty && handHint(fromName: $0) == nil }
        return Score(title: name ?? fallbackTitle, composer: "", notes: notes, bars: bars,
                     tempos: tempos, keyFifths: 0, source: .midi)
    }

    // MARK: - Internals

    struct RawNote {
        var pitch: Int
        var channel: Int
        var startTick: Int
        var endTick: Int
        var velocity: Int
    }

    struct RawTrack {
        var name: String = ""
        var notes: [RawNote] = []
    }

    private static func makeNote(_ raw: RawNote, hand: Hand, ppq: Double) -> Note {
        let duration = max(Double(raw.endTick - raw.startTick) / ppq, 1.0 / 64.0)
        return Note(id: 0, pitch: raw.pitch, onset: Double(raw.startTick) / ppq, duration: duration,
                    hand: hand, bar: 0, velocity: max(1, min(127, raw.velocity)))
    }

    static func handHint(fromName name: String) -> Hand? {
        let lower = name.lowercased()
        if lower.isEmpty { return nil }
        for word in ["right", "upper", "treble", "rh", "droite", "rechte"] where containsWord(lower, word) { return .right }
        for word in ["left", "lower", "bass", "lh", "gauche", "linke"] where containsWord(lower, word) { return .left }
        return nil
    }

    private static func containsWord(_ text: String, _ word: String) -> Bool {
        if word.count > 2 { return text.contains(word) }
        // Two-letter hints must stand alone ("RH", "piano-lh"), not be part of a longer word.
        let tokens = text.split { !$0.isLetter }.map(String.init)
        return tokens.contains(word)
    }

    private static func parseTrack(_ reader: inout ByteReader, tempos: inout [(Int, Double)],
                                   timeSignatures: inout [(Int, TimeSignature)]) throws -> RawTrack {
        var track = RawTrack()
        var tick = 0
        var runningStatus: UInt8 = 0
        var open: [Int: [(tick: Int, velocity: Int)]] = [:] // key = channel * 128 + pitch

        func close(_ key: Int, at tick: Int, into track: inout RawTrack) {
            guard var stack = open[key], let started = stack.popLast() else { return }
            open[key] = stack.isEmpty ? nil : stack
            if tick > started.tick {
                track.notes.append(RawNote(pitch: key % 128, channel: key / 128, startTick: started.tick,
                                           endTick: tick, velocity: started.velocity))
            }
        }

        while !reader.isAtEnd {
            tick += try reader.readVariableLength()
            var status = try reader.readUInt8()
            if status < 0x80 {
                // Running status: this byte is data, reuse the previous status.
                guard runningStatus >= 0x80 else { throw ImportError.malformed("data byte without status") }
                reader.position -= 1
                status = runningStatus
            } else if status < 0xF0 {
                runningStatus = status
            }

            switch status {
            case 0xFF:
                let type = try reader.readUInt8()
                let length = try reader.readVariableLength()
                let payload = try reader.readBytes(length)
                switch type {
                case 0x03:
                    if track.name.isEmpty {
                        track.name = (String(bytes: payload, encoding: .utf8) ?? String(decoding: payload, as: UTF8.self))
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case 0x51 where payload.count == 3:
                    let microseconds = (Int(payload[0]) << 16) | (Int(payload[1]) << 8) | Int(payload[2])
                    if microseconds > 0 { tempos.append((tick, 60_000_000.0 / Double(microseconds))) }
                case 0x58 where payload.count >= 2:
                    let beats = Int(payload[0])
                    let beatType = 1 << Int(min(payload[1], 6))
                    if beats > 0 { timeSignatures.append((tick, TimeSignature(beats: beats, beatType: beatType))) }
                case 0x2F:
                    reader.position = reader.bytes.count
                default:
                    break
                }
            case 0xF0, 0xF7:
                let length = try reader.readVariableLength()
                try reader.skip(length)
            case 0xF1...0xFE:
                // System common / realtime messages do not belong in files; skip conservatively.
                break
            default:
                let kind = status & 0xF0
                let channel = Int(status & 0x0F)
                let first = Int(try reader.readUInt8())
                let needsSecond = kind != 0xC0 && kind != 0xD0
                let second = needsSecond ? Int(try reader.readUInt8()) : 0
                let key = channel * 128 + (first & 0x7F)
                if kind == 0x90 && second > 0 {
                    open[key, default: []].append((tick, second))
                } else if kind == 0x80 || kind == 0x90 {
                    close(key, at: tick, into: &track)
                }
            }
        }
        // Close anything left hanging at the end of the track.
        for key in open.keys.sorted() {
            while open[key] != nil { close(key, at: max(tick, (open[key]?.last?.tick ?? tick) + 1), into: &track) }
        }
        return track
    }
}

struct ByteReader {
    let bytes: [UInt8]
    var position = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    var isAtEnd: Bool { position >= bytes.count }

    mutating func readUInt8() throws -> UInt8 {
        guard position < bytes.count else { throw ImportError.malformed("unexpected end of file") }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func readUInt16() throws -> Int {
        let high = Int(try readUInt8())
        let low = Int(try readUInt8())
        return (high << 8) | low
    }

    mutating func readUInt32() throws -> Int {
        let high = try readUInt16()
        let low = try readUInt16()
        return (high << 16) | low
    }

    mutating func readTag() throws -> String {
        let raw = try readBytes(4)
        return String(decoding: raw, as: UTF8.self)
    }

    mutating func readBytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, position + count <= bytes.count else { throw ImportError.malformed("unexpected end of file") }
        defer { position += count }
        return Array(bytes[position..<position + count])
    }

    mutating func skip(_ count: Int) throws {
        guard count >= 0, position + count <= bytes.count else { throw ImportError.malformed("unexpected end of file") }
        position += count
    }

    mutating func readVariableLength() throws -> Int {
        var value = 0
        for _ in 0..<4 {
            let byte = try readUInt8()
            value = (value << 7) | Int(byte & 0x7F)
            if byte & 0x80 == 0 { return value }
        }
        throw ImportError.malformed("bad variable-length quantity")
    }
}
