import SwiftUI

struct HapticApp: App {
    @State private var paused = false

    var body: some Scene {
        MenuBarExtra("Haptic", systemImage: "hand.tap") {
            Button(paused ? "Resume Haptics" : "Pause Haptics") {
                paused.toggle()
                Task { [paused] in await player.setPaused(paused) }
            }
            Divider()
            Button("Quit Haptic") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
