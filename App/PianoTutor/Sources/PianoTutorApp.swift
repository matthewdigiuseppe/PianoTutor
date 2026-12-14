import SwiftUI

@main
struct PianoTutorApp: App {
    init() {
        if LaunchOptions.autoplay {
            setvbuf(stdout, nil, _IONBF, 0) // so the CI run can read the timing trace
        }
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
    }
}
