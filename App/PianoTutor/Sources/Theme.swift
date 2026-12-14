import SwiftUI
import PianoCore

/// A complete look for the app. The chosen theme id is stored under `Theme.storageKey`.
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    /// nil follows the device's light/dark setting.
    let colorScheme: ColorScheme?

    // Library
    let background: [Color]
    let titleText: Color
    let secondaryText: Color
    let cardPalette: [Color]
    let cardText: Color
    let accent: Color

    // Practice screen
    /// Behind the navigation bar and the controls.
    let chrome: Color
    /// Top-to-bottom gradient behind the falling notes.
    let stage: [Color]
    let stageText: Color
    let guide: Color
    let rightHand: Color
    let leftHand: Color
    let whiteKey: Color
    let blackKey: Color
    let keyBorder: Color
    /// CSS colour for the notes being played in the sheet music.
    let highlightHex: String

    func color(for hand: Hand) -> Color {
        hand == .right ? rightHand : leftHand
    }

    static let storageKey = "themeID"

    static let pastel = Theme(
        id: "pastel",
        name: "Soft pastel",
        colorScheme: .light,
        background: [Color(hex: 0xF7F0FF), Color(hex: 0xFFF2EA)],
        titleText: Color(hex: 0x3A2E5C),
        secondaryText: Color(hex: 0x7A6E99),
        cardPalette: [Color(hex: 0xDCCFF8), Color(hex: 0xFFD6C2), Color(hex: 0xC3EDDC),
                      Color(hex: 0xC9E4FB), Color(hex: 0xFCEBB3), Color(hex: 0xF9CCDB)],
        cardText: Color(hex: 0x3A2E5C),
        accent: Color(hex: 0x8C6FE0),
        chrome: Color(hex: 0xFBF7FF),
        stage: [Color(hex: 0xF3EBFF), Color(hex: 0xFFF1E8)],
        stageText: Color(hex: 0x8A7FA8),
        guide: Color(hex: 0x3A2E5C).opacity(0.14),
        rightHand: Color(hex: 0x8C7AE6),
        leftHand: Color(hex: 0x35B89B),
        whiteKey: .white,
        blackKey: Color(hex: 0x443A63),
        keyBorder: Color(hex: 0xCFC4E8),
        highlightHex: "#7C5CE0"
    )

    static let bold = Theme(
        id: "bold",
        name: "Bright and bold",
        colorScheme: .dark,
        background: [Color(hex: 0x3B1380), Color(hex: 0x1C0B3F)],
        titleText: .white,
        secondaryText: Color.white.opacity(0.75),
        cardPalette: [Color(hex: 0xFF4F9A), Color(hex: 0x12B5CB), Color(hex: 0xFF8A3D),
                      Color(hex: 0x8B5CF6), Color(hex: 0x22B573), Color(hex: 0x3B82F6)],
        cardText: .white,
        accent: Color(hex: 0xFF4F9A),
        chrome: Color(hex: 0x1C0B3F),
        stage: [Color(hex: 0x24104F), Color(hex: 0x3D1478)],
        stageText: Color.white.opacity(0.6),
        guide: Color.white.opacity(0.18),
        rightHand: Color(hex: 0xFF4F9A),
        leftHand: Color(hex: 0x22C7E8),
        whiteKey: .white,
        blackKey: Color(hex: 0x1A0B36),
        keyBorder: Color(hex: 0x1A0B36),
        highlightHex: "#E6207A"
    )

    static let classic = Theme(
        id: "classic",
        name: "Classic",
        colorScheme: nil,
        background: [Color(uiColor: .systemGroupedBackground), Color(uiColor: .systemGroupedBackground)],
        titleText: .primary,
        secondaryText: .secondary,
        cardPalette: [Color(uiColor: .secondarySystemGroupedBackground)],
        cardText: .primary,
        accent: .blue,
        chrome: Color(uiColor: .systemBackground),
        stage: [Color(hex: 0x171A21), Color(hex: 0x171A21)],
        stageText: Color.white.opacity(0.5),
        guide: Color.white.opacity(0.2),
        rightHand: Color(hex: 0x408FFF),
        leftHand: Color(hex: 0xFF9433),
        whiteKey: .white,
        blackKey: .black,
        keyBorder: Color(hex: 0x8E8E93),
        highlightHex: "#1F7AFF"
    )

    static let all: [Theme] = [pastel, bold, classic]

    static func named(_ id: String) -> Theme {
        all.first { $0.id == id } ?? pastel
    }
}

extension Color {
    /// 0xRRGGBB
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
}

/// Which pieces have been played through to the end, kept on the device.
enum PracticeLog {
    private static let key = "finishedPieces"

    static func finishedPieces() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func markFinished(_ id: String) {
        var finished = finishedPieces()
        finished.insert(id)
        UserDefaults.standard.set(finished.sorted(), forKey: key)
    }
}
