import SwiftUI
import PianoCore

/// The practice screen: sheet music, falling notes, keyboard and transport controls.
struct PlayerView: View {
    enum DisplayMode: String, CaseIterable, Identifiable {
        case both = "Both"
        case falling = "Notes"
        case sheet = "Sheet"

        var id: String { rawValue }
    }

    let piece: Piece
    let loaded: LoadedPiece

    @State private var engine: PlaybackEngine
    @State private var mode: DisplayMode
    private let layout: KeyboardLayout

    init(piece: Piece, loaded: LoadedPiece) {
        self.piece = piece
        self.loaded = loaded
        _engine = State(initialValue: PlaybackEngine(score: loaded.score))
        _mode = State(initialValue: loaded.musicXML == nil ? .falling : .both)
        layout = KeyboardLayout(covering: loaded.score.pitchRange, minimumOctaves: 3)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    if mode != .falling {
                        SheetPane(engine: engine, musicXML: loaded.musicXML)
                            .frame(height: mode == .both ? geometry.size.height * 0.45 : geometry.size.height)
                    }
                    if mode != .sheet {
                        FallingPane(engine: engine, layout: layout)
                    }
                }
            }
            KeyboardPane(engine: engine, layout: layout)
                .frame(height: 92)
            TransportBar(engine: engine)
        }
        .navigationTitle(piece.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("View", selection: $mode) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }
        }
        .onAppear {
            if LaunchOptions.autoplay && !engine.isPlaying {
                engine.play()
            }
        }
        .onDisappear {
            engine.pause()
        }
    }
}

// Each pane reads the playhead itself, so only the panes redraw on every frame.

private struct SheetPane: View {
    let engine: PlaybackEngine
    let musicXML: String?

    var body: some View {
        if let musicXML {
            SheetMusicView(musicXML: musicXML, beat: engine.beat)
        } else {
            ContentUnavailableView("No sheet music",
                                   systemImage: "music.note",
                                   description: Text("MIDI files carry no notation. The falling notes still work."))
        }
    }
}

private struct FallingPane: View {
    let engine: PlaybackEngine
    let layout: KeyboardLayout

    var body: some View {
        FallingNotesView(score: engine.score, layout: layout, beat: engine.beat, beatsVisible: 8)
    }
}

private struct KeyboardPane: View {
    let engine: PlaybackEngine
    let layout: KeyboardLayout

    var body: some View {
        var pressed: [Int: Hand] = [:]
        for note in engine.score.soundingNotes(at: engine.beat) {
            pressed[note.pitch] = note.hand
        }
        return KeyboardView(layout: layout, pressed: pressed)
    }
}

private struct TransportBar: View {
    @Bindable var engine: PlaybackEngine

    var body: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { max(engine.beat, 0) },
                                  set: { engine.seek(to: $0) }),
                   in: 0...max(engine.endBeat, 1))
                .accessibilityLabel("Position")

            HStack(spacing: 14) {
                Button {
                    engine.restart()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Back to start")

                Button {
                    engine.togglePlay()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 44, height: 36)
                }
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")

                Text("Bar \(engine.currentBarNumber) of \(engine.score.bars.last?.number ?? "")")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer(minLength: 8)

                Toggle("L", isOn: $engine.soundLeft)
                    .toggleStyle(.button)
                    .tint(HandColors.left)
                    .accessibilityLabel("Left hand sound")
                Toggle("R", isOn: $engine.soundRight)
                    .toggleStyle(.button)
                    .tint(HandColors.right)
                    .accessibilityLabel("Right hand sound")
            }

            HStack(spacing: 10) {
                Image(systemName: "metronome")
                    .foregroundStyle(.secondary)
                Slider(value: $engine.tempoScale, in: 0.25...1.5, step: 0.05)
                    .accessibilityLabel("Tempo")
                Text("\(Int((engine.tempoScale * 100).rounded()))% · \(Int(engine.currentBPM.rounded())) BPM")
                    .font(.footnote.monospacedDigit())
                    .frame(minWidth: 118, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
