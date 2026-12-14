import SwiftUI
import PianoCore

enum HandColors {
    static let right = Color(red: 0.25, green: 0.56, blue: 1.0)
    static let left = Color(red: 1.0, green: 0.58, blue: 0.2)

    static func color(for hand: Hand) -> Color {
        hand == .right ? right : left
    }
}

/// Notes fall toward the keyboard; a note reaches the bottom edge exactly at its onset.
struct FallingNotesView: View {
    let score: Score
    let layout: KeyboardLayout
    let beat: Double
    /// How many beats fit between the top and bottom edges.
    let beatsVisible: Double

    var body: some View {
        Canvas { context, size in
            let keyWidth = size.width / CGFloat(layout.whiteKeyCount)
            let pixelsPerBeat = size.height / CGFloat(beatsVisible)
            func y(_ position: Double) -> CGFloat {
                size.height - CGFloat(position - beat) * pixelsPerBeat
            }

            // Faint guide at every C.
            for pitch in layout.whitePitches where pitch % 12 == 0 {
                guard let frame = layout.frame(for: pitch) else { continue }
                let x = CGFloat(frame.x) * keyWidth
                var guide = Path()
                guide.move(to: CGPoint(x: x, y: 0))
                guide.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(guide, with: .color(.white.opacity(0.08)), lineWidth: 1)
            }

            // Bar lines with bar numbers.
            for bar in score.bars where bar.start >= beat - 0.01 && bar.start <= beat + beatsVisible {
                let lineY = y(bar.start)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: lineY))
                line.addLine(to: CGPoint(x: size.width, y: lineY))
                context.stroke(line, with: .color(.white.opacity(0.2)), lineWidth: 1)
                context.draw(Text(bar.number).font(.caption2).foregroundColor(.white.opacity(0.5)),
                             at: CGPoint(x: 4, y: lineY - 2), anchor: .bottomLeading)
            }

            for note in score.notes {
                if note.onset > beat + beatsVisible { break }
                if note.end < beat { continue }
                guard let frame = layout.frame(for: note.pitch) else { continue }
                let top = y(note.end)
                let bottom = y(note.onset)
                let inset: CGFloat = KeyboardLayout.isBlack(note.pitch) ? 0 : keyWidth * 0.12
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth + inset,
                                  y: top,
                                  width: CGFloat(frame.width) * keyWidth - inset * 2,
                                  height: max(bottom - top - 2, 4))
                let isActive = note.onset <= beat && beat < note.end
                let shape = Path(roundedRect: rect, cornerRadius: min(6, rect.width / 3))
                context.fill(shape, with: .color(HandColors.color(for: note.hand).opacity(isActive ? 1.0 : 0.8)))
                if isActive {
                    context.stroke(shape, with: .color(.white), lineWidth: 2)
                }
                if rect.width >= 16 && rect.height >= 18 {
                    let label = Text(KeyboardLayout.name(of: note.pitch))
                        .font(.system(size: min(13, rect.width * 0.55), weight: .semibold))
                        .foregroundColor(.white)
                    context.draw(label, at: CGPoint(x: rect.midX, y: rect.maxY - 3), anchor: .bottom)
                }
            }
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.13))
        .accessibilityLabel("Falling notes")
    }
}

/// The on-screen keyboard. Keys that should be held right now light up in the hand's colour.
struct KeyboardView: View {
    let layout: KeyboardLayout
    let pressed: [Int: Hand]

    var body: some View {
        Canvas { context, size in
            let keyWidth = size.width / CGFloat(layout.whiteKeyCount)

            for pitch in layout.whitePitches {
                guard let frame = layout.frame(for: pitch) else { continue }
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth + 0.5, y: 0, width: keyWidth - 1, height: size.height)
                let shape = Path(roundedRect: rect, cornerRadius: 3)
                let fill = pressed[pitch].map { HandColors.color(for: $0) } ?? Color.white
                context.fill(shape, with: .color(fill))
                context.stroke(shape, with: .color(.black.opacity(0.35)), lineWidth: 1)
                if pitch % 12 == 0 && keyWidth >= 16 {
                    let label = Text(KeyboardLayout.name(of: pitch, withOctave: true))
                        .font(.system(size: min(11, keyWidth * 0.42)))
                        .foregroundColor(pitch == 60 ? .black : .gray)
                    context.draw(label, at: CGPoint(x: rect.midX, y: size.height - 4), anchor: .bottom)
                }
            }

            for pitch in layout.blackPitches {
                guard let frame = layout.frame(for: pitch) else { continue }
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth, y: 0,
                                  width: CGFloat(frame.width) * keyWidth, height: size.height * 0.62)
                let shape = Path(roundedRect: rect, cornerRadius: 2)
                let fill = pressed[pitch].map { HandColors.color(for: $0) } ?? Color.black
                context.fill(shape, with: .color(fill))
                context.stroke(shape, with: .color(.black), lineWidth: 1)
            }
        }
        .background(Color.black)
        .accessibilityLabel("Keyboard")
    }
}
