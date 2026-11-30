import SwiftUI

let menuBarSymbol = "sensor.radiowaves.left.and.right"

struct HapticApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(haptics: appDelegate.haptics, bridge: appDelegate.bridge)
                .environment(appDelegate.updater)
        }
    }
}
