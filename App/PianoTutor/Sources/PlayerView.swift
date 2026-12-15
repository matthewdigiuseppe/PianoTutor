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
    @State private var mic = MicListener()
    @State private var showInfo = false
    @State private var showFinish = false
    /// Whether the run that just ended was played by the person (true) or by the app.
    @State private var finishedByPlaying = false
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
            KeyboardPane(engine: engine, mic: mic, layout: layout, theme: theme)
                .frame(height: 96)
            ControlBar(engine: engine, mic: mic, theme: theme, setMode: setMode)
        }
        .background(theme.chrome)
        .overlay {
            if showFinish {
                FinishCard(theme: theme,
                           played: finishedByPlaying,
                           playAgain: {
                               showFinish = false
                               engine.restart()
                               engine.play()
                           },
                           myTurn: {
                               showFinish = false
                               setMode(.myTurn)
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
            // The star is for playing it yourself, not for listening to the app play.
            finishedByPlaying = engine.playMode == .myTurn
            if finishedByPlaying { PracticeLog.markFinished(piece.id) }
            withAnimation(.spring(duration: 0.4)) { showFinish = true }
        }
        .onAppear {
            if LaunchOptions.myTurn { setMode(.myTurn) }
            if LaunchOptions.autoplay && !engine.isPlaying {
                engine.play()
            }
        }
        .onDisappear {
            engine.pause()
            mic.stop()
        }
    }

    private func setMode(_ mode: PlaybackEngine.PlayMode) {
        engine.setPlayMode(mode)
        if mode == .myTurn {
            let engine = engine
            mic.onFrame = { frame in engine.hear(frame) }
            mic.start()
        } else {
            mic.stop()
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
    let mic: MicListener
    let layout: KeyboardLayout
    let theme: Theme

    var body: some View {
        var pressed: [Int: Hand] = [:]
        for note in engine.score.soundingNotes(at: engine.beat) where note.hand != engine.handMode.quietHand {
            pressed[note.pitch] = note.hand
        }
        return KeyboardView(layout: layout, theme: theme, pressed: pressed,
                            heard: engine.playMode == .myTurn ? Set(mic.heard) : [])
    }
}

private struct ControlBar: View {
    @Bindable var engine: PlaybackEngine
    let mic: MicListener
    let theme: Theme
    let setMode: (PlaybackEngine.PlayMode) -> Void

    var body: some View {
        VStack(spacing: 10) {
            Picker("Who plays", selection: Binding(get: { engine.playMode }, set: { setMode($0) })) {
                Text("Listen").tag(PlaybackEngine.PlayMode.listen)
                Text("My turn").tag(PlaybackEngine.PlayMode.myTurn)
            }
            .pickerStyle(.segmented)

            if engine.playMode == .myTurn {
                MyTurnStatus(engine: engine, mic: mic, theme: theme)
            }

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

/// What the microphone is doing, and a way past a note it will not hear.
private struct MyTurnStatus: View {
    let engine: PlaybackEngine
    let mic: MicListener
    let theme: Theme

    private var text: String {
        switch mic.state {
        case .off, .starting:
            return "Starting the microphone…"
        case .denied:
            return "The microphone is switched off for PianoTutor. Turn it on in Settings."
        case .unavailable(let reason):
            return reason
        case .listening:
            if !engine.isPlaying { return "Press play, then play the keys as they reach the line." }
            return engine.isWaiting ? "Your turn: play the lit keys" : "Listening…"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: mic.state == .listening ? "mic.fill" : "mic.slash.fill")
                .foregroundStyle(theme.accent)
            Text(text)
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: 4)
            if mic.state == .listening {
                LevelBar(level: mic.level, color: theme.accent)
                    .frame(width: 54, height: 8)
            }
            if engine.isWaiting {
                Button("Skip") { engine.skipStep() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Skip these notes")
            }
        }
        .frame(minHeight: 30)
    }
}

private struct FinishCard: View {
    let theme: Theme
    /// True when the person played it; false when the app played it.
    let played: Bool
    let playAgain: () -> Void
    let myTurn: () -> Void
    let moreSongs: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: played ? "star.fill" : "music.note")
                .font(.system(size: 54))
                .foregroundStyle(played ? Color(hex: 0xF5B301) : theme.accent)
            Text(played ? "You played it to the end!" : "That is the whole song")
                .font(.system(.title2, design: .rounded).weight(.bold))
            Text(played ? "A star is on this song now." : "Ready to try it yourself?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if played {
                    Button("Play again", action: playAgain)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("My turn", action: myTurn)
                        .buttonStyle(.borderedProminent)
                    Button("Listen again", action: playAgain)
                        .buttonStyle(.bordered)
                }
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
                LabeledContent("Title", value: piece.title)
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
