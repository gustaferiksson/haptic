import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let bridge = Bridge(mouse: mouse)
    let haptics = Haptics()
    private lazy var statusMenu = StatusMenu(haptics: haptics, bridge: bridge)
    private var spaces: SpaceTrigger?

    func applicationDidFinishLaunching(_ notification: Notification) {
        spaces = SpaceTrigger(center: NSWorkspace.shared.notificationCenter, player: player) {
            UserDefaults.standard.object(forKey: "switchingSpaces") as? Bool ?? true
        }
        statusMenu.install()
        Task { await haptics.start() }
        Task { [haptics] in await bridge.watch { await haptics.refresh() } }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(playURL)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }
}

// SwiftUI rejects showSettingsWindow: sent from code ("use SettingsLink") but honours its own app-menu item.
@MainActor
func showSettingsWindow() {
    guard let menu = NSApp.mainMenu?.items.first?.submenu,
          let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," })
    else { return }
    NSApp.activate()
    menu.performActionForItem(at: index)
}
