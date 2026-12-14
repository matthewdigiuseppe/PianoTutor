import SwiftUI
import PianoCore

/// The practice screen: sheet music, falling notes, keyboard and controls.
struct PlayerView: View {
    enum DisplayMode: String, CaseIterable, Identifiable {
        case both = "Both"
        case falling = "Notes"
        case sheet = "Sheet"

        var id: String { rawValue }
    }

    let piece: Piece
    let loaded: LoadedPiece

    @AppStorage(Theme.storageKey) private var themeID = Theme.pastel.id
    @Environment(\.dismiss) private var dismiss
    @State private var engine: PlaybackEngine
    @State private var mode: DisplayMode
    @State private var showInfo = false
    @State private var showFinish = false
    private let layout: KeyboardLayout

    private var theme: Theme { Theme.named(themeID) }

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
                        SheetPane(engine: engine, musicXML: loaded.musicXML, theme: theme)
                            .frame(height: mode == .both ? geometry.size.height * 0.45 : geometry.size.height)
                    }
                    if mode != .sheet {
                        FallingPane(engine: engine, layout: layout, theme: theme)
                    }
                }
            }
            KeyboardPane(engine: engine, layout: layout, theme: theme)
                .frame(height: 96)
            ControlBar(engine: engine, theme: theme)
        }
        .background(theme.chrome)
        .overlay {
            if showFinish {
                FinishCard(theme: theme,
                           playAgain: {
                               showFinish = false
                               engine.restart()
                               engine.play()
                           },
                           moreSongs: { dismiss() })
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .navigationTitle(piece.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Picker("View", selection: $mode) {
                    ForEach(DisplayMode.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)

                Button {
                    showInfo = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .accessibilityLabel("About this music")
            }
        }
        .sheet(isPresented: $showInfo) {
            PieceInfoView(piece: piece)
                .presentationDetents([.medium])
        }
        .onChange(of: engine.finishedCount) { _, _ in
            PracticeLog.markFinished(piece.id)
            withAnimation(.spring(duration: 0.4)) { showFinish = true }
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
    let theme: Theme

    var body: some View {
        if let musicXML {
            SheetMusicView(musicXML: musicXML, beat: engine.beat, highlightHex: theme.highlightHex)
        } else {
            ContentUnavailableView("No sheet music for this one",
                                   systemImage: "music.note",
                                   description: Text("This piece only has falling notes for now."))
        }
    }
}

private struct FallingPane: View {
    let engine: PlaybackEngine
    let layout: KeyboardLayout
    let theme: Theme

    var body: some View {
        FallingNotesView(score: engine.score, layout: layout, theme: theme, beat: engine.beat,
                         beatsVisible: 8, quietHand: engine.handMode.quietHand)
    }
}

private struct KeyboardPane: View {
    let engine: PlaybackEngine
    let layout: KeyboardLayout
    let theme: Theme

    var body: some View {
        var pressed: [Int: Hand] = [:]
        for note in engine.score.soundingNotes(at: engine.beat) where note.hand != engine.handMode.quietHand {
            pressed[note.pitch] = note.hand
        }
        return KeyboardView(layout: layout, theme: theme, pressed: pressed)
    }
}

private struct ControlBar: View {
    @Bindable var engine: PlaybackEngine
    let theme: Theme

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Slider(value: Binding(get: { max(engine.beat, 0) },
                                      set: { engine.seek(to: $0) }),
                       in: 0...max(engine.endBeat, 1))
                    .accessibilityLabel("Position in the piece")
                Text("Bar \(engine.currentBarNumber) of \(engine.score.bars.last?.number ?? "")")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Picker("Hands", selection: $engine.handMode) {
                Text("Both hands").tag(PlaybackEngine.HandMode.both)
                Text("Right hand").tag(PlaybackEngine.HandMode.right)
                Text("Left hand").tag(PlaybackEngine.HandMode.left)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 8) {
                SpeedButton(title: "Slower", systemImage: "tortoise.fill", theme: theme) {
                    engine.slower()
                }
                .disabled(!engine.canGoSlower)

                Text(engine.speedLabel)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(minWidth: 84)

                SpeedButton(title: "Faster", systemImage: "hare.fill", theme: theme) {
                    engine.faster()
                }
                .disabled(!engine.canGoFaster)

                Spacer(minLength: 4)

                Button {
                    engine.restart()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 50, height: 50)
                        .background(theme.accent.opacity(0.15), in: Circle())
                }
                .accessibilityLabel("Back to the start")

                Button {
                    engine.togglePlay()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(theme.accent, in: Circle())
                        .shadow(color: theme.accent.opacity(0.35), radius: 8, y: 4)
                }
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(theme.chrome)
    }
}

private struct SpeedButton: View {
    let title: String
    let systemImage: String
    let theme: Theme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.system(.caption2, design: .rounded).weight(.semibold))
            }
            .foregroundStyle(theme.accent)
            .frame(width: 58, height: 50)
            .background(theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

private struct FinishCard: View {
    let theme: Theme
    let playAgain: () -> Void
    let moreSongs: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "star.fill")
                .font(.system(size: 54))
                .foregroundStyle(Color(hex: 0xF5B301))
            Text("You reached the end!")
                .font(.system(.title2, design: .rounded).weight(.bold))
            Text("A star is on this song now.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Play again", action: playAgain)
                    .buttonStyle(.borderedProminent)
                Button("More songs", action: moreSongs)
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.top, 6)
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
        .padding(24)
    }
}

/// Where the music came from and under which licence.
private struct PieceInfoView: View {
    let piece: Piece

    var body: some View {
        NavigationStack {
            List {
                LabeledContent("Title", value: piece.displayTitle)
                LabeledContent("Composer", value: piece.composer)
                if let arranger = piece.arranger {
                    LabeledContent("Arranged by", value: arranger)
                }
                LabeledContent("Level", value: piece.difficultyLabel)
                Section("Licence") {
                    Text(piece.licence)
                }
                Section("Source") {
                    Text(piece.sourceURL)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("About this music")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
