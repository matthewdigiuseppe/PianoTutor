import Foundation

/// Command-line switches used by the automated simulator run in CI. They do nothing in normal use.
///   -openPiece <id>   open this piece at launch
///   -autoplay         start playing as soon as the player appears
///   -mute             never start the audio engine
///   -myTurn           open pieces in My turn mode (microphone)
///   -soundCheck       open the sound check sheet at launch
enum LaunchOptions {
    private static let arguments = ProcessInfo.processInfo.arguments

    private static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static var openPieceID: String? { value(after: "-openPiece") }
    static var autoplay: Bool { arguments.contains("-autoplay") }
    static var mute: Bool { arguments.contains("-mute") }
    static var myTurn: Bool { arguments.contains("-myTurn") }
    static var soundCheck: Bool { arguments.contains("-soundCheck") }
}
