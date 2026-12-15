import SwiftUI
import PianoCore

/// A place to try the microphone without a song: play a key and see whether the app hears it.
struct SoundCheckView: View {
    @AppStorage(Theme.storageKey) private var themeID = Theme.pastel.id
    @Environment(\.dismiss) private var dismiss
    @State private var mic = MicListener()

    private let layout = KeyboardLayout(covering: 36...95, minimumOctaves: 5)
    private var theme: Theme { Theme.named(themeID) }

    private var message: String {
        switch mic.state {
        case .off, .starting:
            return "Starting the microphone…"
        case .listening:
            return mic.heard.isEmpty ? "Play a key on your piano" : "I hear"
        case .denied:
            return "PianoTutor is not allowed to use the microphone. Turn it on in Settings."
        case .unavailable(let reason):
            return reason
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Spacer(minLength: 0)
                Text(message)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Text(mic.heard.map { KeyboardLayout.name(of: $0, withOctave: true) }.joined(separator: "  "))
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .foregroundStyle(theme.accent)
                    .frame(height: 58)
                    .minimumScaleFactor(0.5)
                LevelBar(level: mic.level, color: theme.accent)
                    .frame(height: 10)
                    .padding(.horizontal, 40)
                KeyboardView(layout: layout, theme: theme,
                             pressed: Dictionary(uniqueKeysWithValues: mic.heard.map { ($0, Hand.right) }),
                             heard: [])
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("Try single keys first, then two keys together. If the wrong key lights up, or nothing does, tell the grown-up who set this up which key it was.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(theme.chrome)
            .navigationTitle("Sound check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { mic.start() }
        .onDisappear { mic.stop() }
    }
}

/// A simple loudness bar: empty in a quiet room, full when the piano is loud.
struct LevelBar: View {
    let level: Float
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let fraction = CGFloat(min(max((level + 60) / 55, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                Capsule().fill(color).frame(width: max(geometry.size.width * fraction, 6))
            }
        }
        .accessibilityLabel("Microphone level")
    }
}
