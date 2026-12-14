import SwiftUI
import PianoCore

struct LibraryView: View {
    @State private var pieces = Library.bundledPieces()
    @State private var path: [Piece] = []

    var body: some View {
        NavigationStack(path: $path) {
            List(pieces) { piece in
                NavigationLink(value: piece) {
                    PieceRow(piece: piece)
                }
            }
            .navigationTitle("PianoTutor")
            .navigationDestination(for: Piece.self) { piece in
                PieceLoaderView(piece: piece)
            }
            .onAppear {
                // Test hook: `-openPiece <id>` on the command line jumps straight to a piece.
                if path.isEmpty, let id = LaunchOptions.openPieceID,
                   let piece = pieces.first(where: { $0.id == id }) {
                    path = [piece]
                }
            }
            .overlay {
                if pieces.isEmpty {
                    ContentUnavailableView("No pieces found",
                                           systemImage: "music.note.list",
                                           description: Text("The bundled Scores folder is missing or empty."))
                }
            }
        }
    }
}

private struct PieceRow: View {
    let piece: Piece

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(piece.title)
                    .font(.headline)
                Text(piece.composer)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(piece.licence)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            DifficultyDots(level: piece.difficulty)
        }
        .padding(.vertical, 2)
    }
}

private struct DifficultyDots: View {
    let level: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { index in
                Circle()
                    .fill(index <= level ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityLabel("Difficulty \(level) of 5")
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
        .navigationTitle(piece.title)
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
