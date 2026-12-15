import SwiftUI
import PianoCore

/// Notes fall toward the keyboard; a note reaches the bottom edge exactly at its onset.
struct FallingNotesView: View {
    let score: Score
    let layout: KeyboardLayout
    let theme: Theme
    let beat: Double
    /// How many beats fit between the top and bottom edges.
    let beatsVisible: Double
    /// A hand that is switched off is drawn faintly.
    let quietHand: Hand?

    var body: some View {
        Canvas { context, size in
            let keyWidth = size.width / CGFloat(layout.whiteKeyCount)
            let pixelsPerBeat = size.height / CGFloat(beatsVisible)
            func y(_ position: Double) -> CGFloat {
                size.height - CGFloat(position - beat) * pixelsPerBeat
            }

            // Background.
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: theme.stage),
                                               startPoint: .zero,
                                               endPoint: CGPoint(x: 0, y: size.height)))

            // Faint guide at every C.
            for pitch in layout.whitePitches where pitch % 12 == 0 {
                guard let frame = layout.frame(for: pitch) else { continue }
                let x = CGFloat(frame.x) * keyWidth
                var guide = Path()
                guide.move(to: CGPoint(x: x, y: 0))
                guide.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(guide, with: .color(theme.guide.opacity(0.5)), lineWidth: 1)
            }

            // Bar lines with bar numbers.
            for bar in score.bars where bar.start >= beat - 0.01 && bar.start <= beat + beatsVisible {
                let lineY = y(bar.start)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: lineY))
                line.addLine(to: CGPoint(x: size.width, y: lineY))
                context.stroke(line, with: .color(theme.guide), lineWidth: 1)
                context.draw(Text(bar.number).font(.caption2).foregroundColor(theme.stageText),
                             at: CGPoint(x: 4, y: lineY - 2), anchor: .bottomLeading)
            }

            for note in score.notes {
                if note.onset > beat + beatsVisible { break }
                if note.end < beat { continue }
                guard let frame = layout.frame(for: note.pitch) else { continue }
                let top = y(note.end)
                let bottom = y(note.onset)
                let inset: CGFloat = KeyboardLayout.isBlack(note.pitch) ? 0 : keyWidth * 0.1
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth + inset,
                                  y: top,
                                  width: CGFloat(frame.width) * keyWidth - inset * 2,
                                  height: max(bottom - top - 3, 6))
                let isQuiet = note.hand == quietHand
                let isActive = note.onset <= beat && beat < note.end && !isQuiet
                let color = theme.color(for: note.hand)
                let shape = Path(roundedRect: rect, cornerRadius: min(10, rect.width / 2.2))
                context.fill(shape, with: .color(color.opacity(isQuiet ? 0.22 : (isActive ? 1.0 : 0.88))))
                if isQuiet { continue }
                context.stroke(shape, with: .color(.white.opacity(isActive ? 1.0 : 0.35)), lineWidth: isActive ? 2.5 : 1)
                if rect.width >= 16 && rect.height >= 18 {
                    let label = Text(KeyboardLayout.name(of: note.pitch))
                        .font(.system(size: min(13, rect.width * 0.55), weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    context.draw(label, at: CGPoint(x: rect.midX, y: rect.maxY - 3), anchor: .bottom)
                }
            }

            // The line the notes land on.
            var landing = Path()
            landing.move(to: CGPoint(x: 0, y: size.height - 1))
            landing.addLine(to: CGPoint(x: size.width, y: size.height - 1))
            context.stroke(landing, with: .color(theme.accent.opacity(0.7)), lineWidth: 2)
        }
        .accessibilityLabel("Falling notes")
    }
}

/// The on-screen keyboard. Keys that should be held right now light up in the hand's colour.
struct KeyboardView: View {
    let layout: KeyboardLayout
    let theme: Theme
    let pressed: [Int: Hand]
    /// Keys the microphone hears right now; each gets a dot.
    let heard: Set<Int>

    var body: some View {
        Canvas { context, size in
            let keyWidth = size.width / CGFloat(layout.whiteKeyCount)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(theme.keyBorder))

            for pitch in layout.whitePitches {
                guard let frame = layout.frame(for: pitch) else { continue }
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth + 0.75, y: 0, width: keyWidth - 1.5, height: size.height - 1)
                let shape = Path(roundedRect: rect, cornerRadius: min(5, keyWidth / 4))
                let fill = pressed[pitch].map { theme.color(for: $0) } ?? theme.whiteKey
                context.fill(shape, with: .color(fill))
                if pitch % 12 == 0 && keyWidth >= 16 {
                    let label = Text(KeyboardLayout.name(of: pitch, withOctave: true))
                        .font(.system(size: min(11, keyWidth * 0.42), weight: pitch == 60 ? .bold : .regular, design: .rounded))
                        .foregroundColor(pressed[pitch] == nil ? Color(hex: 0x8E8E93) : .white)
                    context.draw(label, at: CGPoint(x: rect.midX, y: size.height - 5), anchor: .bottom)
                }
            }

            for pitch in layout.blackPitches {
                guard let frame = layout.frame(for: pitch) else { continue }
                let rect = CGRect(x: CGFloat(frame.x) * keyWidth, y: -4,
                                  width: CGFloat(frame.width) * keyWidth, height: size.height * 0.62 + 4)
                let shape = Path(roundedRect: rect, cornerRadius: min(4, keyWidth / 5))
                let fill = pressed[pitch].map { theme.color(for: $0) } ?? theme.blackKey
                context.fill(shape, with: .color(fill))
            }

            // A dot on every key the microphone hears.
            for pitch in heard {
                guard let frame = layout.frame(for: pitch) else { continue }
                let isBlack = KeyboardLayout.isBlack(pitch)
                let radius = min(keyWidth * (isBlack ? 0.22 : 0.3), 9)
                let center = CGPoint(x: (CGFloat(frame.x) + CGFloat(frame.width) / 2) * keyWidth,
                                     y: isBlack ? size.height * 0.62 - radius - 6 : size.height - radius - 22)
                let dot = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(Color(hex: 0xF5B301)))
                context.stroke(dot, with: .color(.white), lineWidth: 1.5)
            }
        }
        .accessibilityLabel("Keyboard")
    }
}
