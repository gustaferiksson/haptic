import AppKit
import SwiftUI

@Observable @MainActor
final class MenuHighlight {
    var item: NSUserInterfaceItemIdentifier?
}

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    static let width: CGFloat = 300
    static let badgeSize: CGFloat = 26
    static let hapticsItem = NSUserInterfaceItemIdentifier("haptics")
    static let problemItem = NSUserInterfaceItemIdentifier("problem")

    let menu = NSMenu()
    let highlight = MenuHighlight()
    private let haptics: Haptics
    private let bridge: Bridge
    private let updater: AppUpdater
    private var statusItem: NSStatusItem?

    init(haptics: Haptics, bridge: Bridge, updater: AppUpdater) {
        self.haptics = haptics
        self.bridge = bridge
        self.updater = updater
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        menu.minimumWidth = Self.width
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        statusItem = item
        updateImage()
        Task { [haptics] in
            for await _ in Observations({ haptics.paused }) {
                updateImage()
            }
        }
        Task { [haptics] in
            for await showsIcon in Observations({ haptics.showsMenuBarIcon }) {
                item.isVisible = showsIcon
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let hapticsItem = rowItem(Self.hapticsItem, "Haptics", #selector(togglePaused), HapticsRow(haptics: haptics, highlight: highlight))
        let problemItems = problem.map { [rowItem(Self.problemItem, $0, #selector(openProblem), ProblemRow(title: $0, highlight: highlight))] } ?? []
        var items = [hapticsItem] + problemItems + [.separator()]
        if let staged = updater.staged {
            items.append(actionItem("Install Haptic \(staged.version) and Relaunch", #selector(installUpdate), key: ""))
        }
        if NSEvent.modifierFlags.contains(.option) {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            let info = NSMenuItem(title: "Haptic \(version) (\(build))", action: nil, keyEquivalent: "")
            info.isEnabled = false
            if updater.staged != nil { items.append(.separator()) }
            items += [info, .separator()]
        }
        menu.items = items + [
            actionItem("Haptic Settings…", #selector(openSettings), key: ","),
            actionItem("Quit Haptic", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp),
        ]
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        highlight.item = item?.identifier
    }

    func menuDidClose(_ menu: NSMenu) {
        highlight.item = nil
    }

    private var problem: String? {
        if haptics.needsApproval { return "Allow Haptic in the Background" }
        guard bridge.linked, UserDefaults.standard.object(forKey: "device.mouse") as? Bool ?? true else { return nil }
        if bridge.state == .optionsNotInstalled { return "Logi Options+ Isn’t Installed" }
        if bridge.state == .serviceNotRunning { return "Logi Options+ Isn’t Running" }
        if bridge.state == .didNotLoad { return "Logi Options+ Bridge Didn’t Start" }
        return nil
    }

    private func updateImage() {
        statusItem?.button?.image = NSImage(
            systemSymbolName: menuBarSymbol,
            variableValue: haptics.paused ? 0 : 1,
            accessibilityDescription: haptics.paused ? "Haptic, off" : "Haptic"
        )
    }

    private func rowItem<Content: View>(_ id: NSUserInterfaceItemIdentifier, _ title: String, _ action: Selector, _ row: Content) -> NSMenuItem {
        let view = MenuRowHostingView(rootView: row)
        view.setFrameSize(view.fittingSize)
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.view = view
        item.identifier = id
        item.target = self
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, key: String, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        // macOS assigns symbols to items like Settings… and Quit, and 27 shows only some of them; Wi-Fi's menu shows none.
        if #available(macOS 27, *) { item.preferredImageVisibility = .hidden }
        return item
    }

    @objc private func togglePaused() {
        haptics.setPaused(!haptics.paused)
    }

    @objc private func openProblem() {
        menu.cancelTracking()
        UserDefaults.standard.set((haptics.needsApproval ? SettingsTab.general : .devices).rawValue, forKey: "settingsTab")
        showSettingsWindow()
    }

    @objc private func installUpdate() {
        updater.installAndRelaunch()
    }

    @objc private func openSettings() {
        showSettingsWindow()
    }
}

// Custom menu item views get mouse events but no action; sending it here matches a standard item's click.
private final class MenuRowHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseUp(with event: NSEvent) {
        guard let item = enclosingMenuItem, item.isEnabled, let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }
}
