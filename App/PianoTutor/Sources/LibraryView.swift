import SwiftUI
import PianoCore

private struct LibrarySection: Identifiable {
    let title: String
    let pieces: [Piece]
    var id: String { title }
}

struct LibraryView: View {
    @AppStorage(Theme.storageKey) private var themeID = Theme.pastel.id
    @State private var pieces = Library.bundledPieces()
    @State private var path: [Piece] = []
    @State private var finished = PracticeLog.finishedPieces()
    @State private var showSoundCheck = false

    private var theme: Theme { Theme.named(themeID) }

    private var sections: [LibrarySection] {
        let christmas = pieces.filter { $0.tags.contains("christmas") }
        let others = pieces.filter { !$0.tags.contains("christmas") }
        let candidates = [
            LibrarySection(title: "Christmas songs", pieces: christmas),
            LibrarySection(title: "Easy to start", pieces: others.filter { $0.difficulty <= 2 }),
            LibrarySection(title: "A bit harder", pieces: others.filter { $0.difficulty == 3 }),
            LibrarySection(title: "For later", pieces: others.filter { $0.difficulty >= 4 })
        ]
        return candidates.filter { !$0.pieces.isEmpty }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PianoTutor")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.titleText)
                        Text("What do you want to play today?")
                            .font(.system(.title3, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }

                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(section.title)
                                .font(.system(.title2, design: .rounded).weight(.bold))
                                .foregroundStyle(theme.titleText)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 230), spacing: 14)],
                                      spacing: 14) {
                                ForEach(section.pieces) { piece in
                                    NavigationLink(value: piece) {
                                        SongCard(piece: piece,
                                                 color: cardColor(for: piece),
                                                 theme: theme,
                                                 isFinished: finished.contains(piece.id))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if pieces.isEmpty {
                        ContentUnavailableView("No pieces found",
                                               systemImage: "music.note.list",
                                               description: Text("The bundled Scores folder is missing or empty."))
                    }
                }
                .padding(20)
            }
            .background(
                LinearGradient(colors: theme.background, startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSoundCheck = true
                    } label: {
                        Image(systemName: "mic.fill")
                    }
                    .accessibilityLabel("Sound check")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Plain buttons rather than a Picker, so the looks show at once
                        // instead of behind a "Look" submenu.
                        ForEach(Theme.all) { option in
                            Button {
                                themeID = option.id
                            } label: {
                                if option.id == themeID {
                                    Label(option.name, systemImage: "checkmark")
                                } else {
                                    Text(option.name)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "paintpalette.fill")
                    }
                    .accessibilityLabel("Choose a look")
                }
            }
            .navigationDestination(for: Piece.self) { piece in
                PieceLoaderView(piece: piece)
            }
            .sheet(isPresented: $showSoundCheck) {
                SoundCheckView()
            }
            .onAppear {
                finished = PracticeLog.finishedPieces()
                // Test hook: `-openPiece <id>` on the command line jumps straight to a piece.
                if path.isEmpty, let id = LaunchOptions.openPieceID,
                   let piece = pieces.first(where: { $0.id == id }) {
                    path = [piece]
                }
                if LaunchOptions.soundCheck { showSoundCheck = true }
            }
        }
        .tint(theme.accent)
        .preferredColorScheme(theme.colorScheme)
    }

    private func cardColor(for piece: Piece) -> Color {
        let index = pieces.firstIndex(of: piece) ?? 0
        return theme.cardPalette[index % theme.cardPalette.count]
    }
}

private struct SongCard: View {
    let piece: Piece
    let color: Color
    let theme: Theme
    let isFinished: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(piece.emoji ?? "🎵")
                    .font(.system(size: 40))
                Spacer()
                if isFinished {
                    Image(systemName: "star.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(hex: 0xF5B301))
                        .padding(7)
                        .background(.white, in: Circle())
                        .accessibilityLabel("Played to the end")
                }
            }
            Spacer(minLength: 4)
            Text(piece.displayTitle)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(theme.cardText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(piece.composer)
                .font(.caption)
                .foregroundStyle(theme.cardText.opacity(0.72))
                .lineLimit(1)
            Text(piece.difficultyLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.cardText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white.opacity(0.3), in: Capsule())
                .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Reads the file, then shows the player or the reason it could not be opened.
struct PieceLoaderView: View {
    let piece: Piece

    private enum LoadState {
        case loading
        case loaded(LoadedPiece)
        case failed(String)
    }

    @State private var state: LoadState = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
            case .loaded(let loaded):
                PlayerView(piece: piece, loaded: loaded)
            case .failed(let message):
                ContentUnavailableView("Could not open this piece",
                                       systemImage: "exclamationmark.triangle",
                                       description: Text(message))
            }
        }
        .navigationTitle(piece.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard case .loading = state else { return }
            do {
                state = .loaded(try Library.load(piece))
            } catch let error as ImportError {
                state = .failed(error.description)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
