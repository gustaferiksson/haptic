import SwiftUI

let menuBarSymbol = "sensor.radiowaves.left.and.right"

struct HapticApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            HapticMenu(haptics: appDelegate.haptics, bridge: appDelegate.bridge)
        } label: {
            MenuBarLabel(haptics: appDelegate.haptics)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(haptics: appDelegate.haptics, bridge: appDelegate.bridge)
        }
    }
}

struct MenuBarLabel: View {
    let haptics: Haptics

    var body: some View {
        Image(systemName: menuBarSymbol, variableValue: haptics.paused ? 0 : 1)
            .accessibilityLabel(haptics.paused ? "Haptic, paused" : "Haptic")
    }
}

struct HapticMenu: View {
    let haptics: Haptics
    let bridge: Bridge

    var body: some View {
        Text(haptics.statusLine)
        if let problem {
            Button(problem, action: showSettingsWindow)
        }
        Button(haptics.paused ? "Resume Haptics" : "Pause Haptics", action: haptics.togglePaused)
        Divider()
        Button("Settings…", action: showSettingsWindow)
            .keyboardShortcut(",")
        Button("Quit Haptic") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var problem: String? {
        guard bridge.linked else { return nil }
        if bridge.state == .optionsNotInstalled { return "Logi Options+ Isn’t Installed…" }
        if bridge.state == .serviceNotRunning { return "Logi Options+ Isn’t Running…" }
        if bridge.state == .didNotLoad { return "Logi Options+ Bridge Didn’t Start…" }
        return nil
    }
}
