import AppKit
import EventKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let bridge = Bridge(mouse: mouse)
    let haptics = Haptics.shared
    let updater = AppUpdater()
    private lazy var statusMenu = StatusMenu(haptics: haptics, bridge: bridge, updater: updater)
    private var triggers: [AnyObject] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared.notificationCenter
        let output = TriggerOutput(center: workspace, player: player) { $0.isOn }
        triggers = [
            SpaceTrigger(center: workspace, player: player) { Trigger.switchingSpaces.isOn },
            DisplayTrigger(changes: watchDisplays(), externals: onlineExternalDisplays(), output: output),
            DiskTrigger(center: workspace, output: output),
            SnapTrigger(center: DistributedNotificationCenter.default(), output: output),
            ScreenshotTrigger(query: screenshotQuery(), center: .default, output: output),
            VolumeTrigger(states: watchVolume(), initial: volumeState(), output: output),
            CaptureTrigger(states: watchCapture(), initial: captureInUse(), output: output),
            CalendarTrigger(nextStart: nextEventStart, replanOn: [
                (.default, .EKEventStoreChanged),
                (.default, .NSCalendarDayChanged),
                (.default, UserDefaults.didChangeNotification),
                (workspace, NSWorkspace.didWakeNotification),
            ], output: output),
        ]
        if hasBattery { triggers.append(PowerTrigger(states: watchPower(), initial: powerState(), output: output)) }
        keepClaudeHooksCurrent()
        statusMenu.install()
        updater.start()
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
