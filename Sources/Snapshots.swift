#if DEBUG
import AppKit
import EventKit
import HapticCore
import SwiftUI

@MainActor
enum Snapshots {
    nonisolated static let output = UserDefaults.standard.string(forKey: "settingsSnapshot").map { URL(filePath: $0, directoryHint: .isDirectory) }

    private struct Scenario {
        var name: String
        var state = BridgeState.ready
        var linked = true
        var canConnect = true
        var mouseConnected = true
        var target: DeviceKind? = .mouse
        var trackpad = DeviceStatus(kind: .trackpad, available: false, detail: "The built-in trackpad is unavailable while the lid is closed.")
        var needsApproval = false
        var paused = false
        var commandLineTool = CommandLineToolState.notInstalled
        var highlighted: NSUserInterfaceItemIdentifier?
        var stagedUpdate: String?
    }

    static func capture(to directory: URL) async -> Never {
        NSApp.setActivationPolicy(.prohibited)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let builtIn = DeviceStatus(kind: .trackpad, available: true, detail: "Built-in Trackpad")
        let devices = [
            Scenario(name: "checking", state: .checking, target: nil),
            Scenario(name: "options-not-installed", state: .optionsNotInstalled, linked: false, target: nil),
            Scenario(name: "service-not-running", state: .serviceNotRunning, target: nil),
            Scenario(name: "bridge-not-installed", state: .notInstalled, linked: false, target: .trackpad, trackpad: builtIn),
            Scenario(name: "bridge-not-installed-outside-applications", state: .notInstalled, linked: false, canConnect: false, target: .trackpad, trackpad: builtIn),
            Scenario(name: "bridge-starting", state: .starting, target: nil),
            Scenario(name: "bridge-didnt-load", state: .didNotLoad, target: nil),
            Scenario(name: "mouse-not-connected", mouseConnected: false, target: .trackpad, trackpad: builtIn),
            Scenario(name: "ready"),
            Scenario(name: "ready-no-trackpad", trackpad: DeviceStatus(kind: .trackpad, available: false, detail: "No Force Touch trackpad.")),
        ]
        for scenario in devices {
            let (haptics, bridge, _) = models(for: scenario)
            await writeSettings(DevicesSettings(haptics: haptics, bridge: bridge), title: "Devices", name: "devices-\(scenario.name)", in: directory)
        }
        let general = [
            Scenario(name: "cli-not-installed"),
            Scenario(name: "cli-installed", commandLineTool: .installed(path: "/opt/homebrew/bin/haptic")),
            Scenario(name: "cli-occupied", commandLineTool: .occupied),
            Scenario(name: "cli-stale", commandLineTool: .stale),
            Scenario(name: "needs-approval", needsApproval: true),
            Scenario(name: "update-ready", stagedUpdate: "0.2.0"),
        ]
        for scenario in general {
            let (haptics, _, updater) = models(for: scenario)
            let general = GeneralSettings(haptics: haptics).environment(updater)
            await writeSettings(general, title: "General", name: "general-\(scenario.name)", in: directory)
        }
        await captureTriggers(to: directory)

        let magic = DeviceStatus(kind: .trackpad, available: true, detail: "Magic Trackpad")
        let menus = [
            Scenario(name: "on"),
            Scenario(name: "trackpad", mouseConnected: false, target: .trackpad, trackpad: magic, highlighted: StatusMenu.hapticsItem),
            Scenario(name: "paused", paused: true),
            Scenario(name: "service-not-running", state: .serviceNotRunning, target: .trackpad, trackpad: builtIn),
            Scenario(name: "needs-approval", needsApproval: true, highlighted: StatusMenu.hapticsItem),
            Scenario(name: "no-device", state: .notInstalled, linked: false, target: nil),
            Scenario(name: "update-ready", stagedUpdate: "0.2.0"),
        ]
        for scenario in menus {
            let (haptics, bridge, updater) = models(for: scenario)
            let statusMenu = StatusMenu(haptics: haptics, bridge: bridge, updater: updater)
            statusMenu.highlight.item = scenario.highlighted
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                statusMenu.menuNeedsUpdate(statusMenu.menu)
                let file = directory.appending(path: "menu-\(scenario.name)-\(appearance == .aqua ? "light" : "dark").png")
                guard await write(imitation(of: statusMenu.menu), to: file) else { fail(#line) }
            }
        }

        for (name, value) in [("on", 1.0), ("paused", 0.0)] {
            guard let symbol = NSImage(systemSymbolName: menuBarSymbol, variableValue: value, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular))
            else { fail(#line) }
            for (bar, glyph, suffix) in [(NSColor(white: 0.93, alpha: 1), NSColor.black, "light"), (NSColor(white: 0.12, alpha: 1), .white, "dark")] {
                guard let png = menuBar(symbol, bar: bar, glyph: glyph) else { fail(#line) }
                try? png.write(to: directory.appending(path: "label-\(name)-\(suffix)@2x.png"))
            }
        }
        exit(0)
    }

    private static func captureTriggers(to directory: URL) async {
        let cli = "/Applications/Haptic.app/Contents/Helpers/haptic"
        let home = FileManager.default.temporaryDirectory.appending(path: "haptic-snapshots-\(UUID().uuidString.prefix(8))")
        let fresh = claudeSettings(in: home, "fresh", sampleClaudeSettings)
        let installed = claudeSettings(in: home, "installed", sampleClaudeSettings)
        let moved = claudeSettings(in: home, "moved", sampleClaudeSettings)
        let invalid = claudeSettings(in: home, "invalid", "{\n  \"model\": \"opus\",\n}\n")
        guard (try? ClaudeSettingsChange(.install(cli: cli), file: installed).apply()) != nil,
              (try? ClaudeSettingsChange(.install(cli: "/Users/you/Downloads/Haptic.app/Contents/Helpers/haptic"), file: moved).apply()) != nil,
              let install = try? ClaudeSettingsChange(.install(cli: cli), file: fresh),
              let remove = try? ClaudeSettingsChange(.remove, file: installed),
              (try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: moved.deletingLastPathComponent().path)) != nil
        else { fail(#line) }

        let laptop = Trigger.allCases
        let desktop = Trigger.allCases.filter { !$0.needsBattery && $0 != .windowSnapping }
        let scenarios: [(String, [Trigger], EKAuthorizationStatus, URL)] = [
            ("laptop", laptop, .notDetermined, fresh),
            ("desktop-set-up", desktop, .fullAccess, installed),
            ("calendar-denied-refresh-failed", laptop, .denied, moved),
            ("invalid-json", desktop, .notDetermined, invalid),
            ("no-claude", desktop, .notDetermined, home.appending(path: "missing/.claude/settings.json")),
        ]
        for (name, triggers, access, settings) in scenarios {
            let tab = TriggersSettings(triggers: triggers, calendarAccess: access, claudeSettings: settings, cli: cli)
            await writeSettings(tab, title: "Triggers", name: "triggers-\(name)", in: directory)
        }

        for (name, change, changed) in [("install", install, false), ("remove", remove, false), ("changed", install, true)] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                let sheet = ClaudeHooksSheet(change: change, changedWhileReviewing: changed, confirm: {}, cancel: {})
                let window = UnconstrainedWindow(contentViewController: NSHostingController(rootView: sheet.background(.windowBackground)))
                window.styleMask = [.borderless]
                let file = directory.appending(path: "sheet-claude-\(name)-\(appearance == .aqua ? "light" : "dark").png")
                guard await write(window, to: file) else { fail(#line) }
            }
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: moved.deletingLastPathComponent().path)
        try? FileManager.default.removeItem(at: home)
    }

    private static func claudeSettings(in home: URL, _ name: String, _ contents: String) -> URL {
        let file = home.appending(path: "\(name)/.claude/settings.json")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(contents.utf8).write(to: file)
        return file
    }

    private static let sampleClaudeSettings = """
        {
          "model": "opus",
          "permissions": {
            "allow": [
              "Bash(git status)"
            ]
          },
          "hooks": {
            "Notification": [
              {
                "matcher": "permission_prompt",
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/.claude/hooks/notify.sh"
                  }
                ]
              }
            ],
            "SessionStart": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/.claude/hooks/start.sh"
                  }
                ]
              }
            ]
          },
          "statusLine": {
            "type": "command",
            "command": "~/.claude/statusline.sh"
          }
        }

        """

    private static func models(for scenario: Scenario) -> (Haptics, Bridge, AppUpdater) {
        let haptics = Haptics()
        haptics.paused = scenario.paused
        haptics.mouseConnected = scenario.mouseConnected
        haptics.needsApproval = scenario.needsApproval
        haptics.commandLineTool = scenario.commandLineTool
        let mouse = DeviceStatus(kind: .mouse, available: scenario.target == .mouse, detail: "MX Master 4 via HapticBridge 0.1.0")
        haptics.status = Status(version: "0.1", paused: scenario.paused, target: scenario.target, devices: [mouse, scenario.trackpad])
        let bridge = Bridge(mouse: MouseBackend(socketPath: "/dev/null"))
        bridge.state = scenario.state
        bridge.linked = scenario.linked
        bridge.canConnect = scenario.canConnect
        let updater = AppUpdater()
        updater.simulateStaged(scenario.stagedUpdate)
        return (haptics, bridge, updater)
    }

    // The real row views, with separators and standard items imitated around them: off screen AppKit can't draw a standard menu.
    private static func imitation(of menu: NSMenu) -> NSWindow {
        let width = StatusMenu.width
        let rows = menu.items.map { item -> NSView in
            if let view = item.view {
                item.view = nil
                return view
            }
            guard !item.isSeparatorItem else {
                let separator = NSBox(frame: NSRect(x: 14, y: 0, width: width - 28, height: 12))
                separator.boxType = .separator
                let row = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 12))
                row.addSubview(separator)
                return row
            }
            let row = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 24))
            let title = NSTextField(labelWithString: item.title)
            title.font = .menuFont(ofSize: 0)
            title.frame = NSRect(x: 14, y: 4, width: width - 28, height: 16)
            row.addSubview(title)
            guard !item.keyEquivalent.isEmpty else { return row }
            let key = NSTextField(labelWithString: "⌘\(item.keyEquivalent.uppercased())")
            key.font = .menuFont(ofSize: 0)
            key.textColor = .secondaryLabelColor
            key.alignment = .right
            key.frame = NSRect(x: width - 62, y: 4, width: 48, height: 16)
            row.addSubview(key)
            return row
        }
        let height = rows.map(\.frame.height).reduce(12, +)
        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.material = .menu
        background.state = .active
        var top = height - 6
        for row in rows {
            row.setFrameOrigin(NSPoint(x: 0, y: top - row.frame.height))
            background.addSubview(row)
            top -= row.frame.height
        }
        let window = UnconstrainedWindow(contentRect: background.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = background
        return window
    }

    // Fills the template the way the menu bar does (.sourceAtop keeps its alpha), on a 24 pt bar at 2x.
    private static func menuBar(_ template: NSImage, bar: NSColor, glyph: NSColor) -> Data? {
        let size = NSSize(width: template.size.width + 16, height: 24)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        let filled = NSImage(size: template.size, flipped: false) { rect in
            template.draw(in: rect)
            glyph.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        bar.setFill()
        NSRect(origin: .zero, size: size).fill()
        filled.draw(at: NSPoint(x: 8, y: ((size.height - template.size.height) / 2).rounded()), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func writeSettings(_ tab: some View, title: String, name: String, in directory: URL) async {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: appearance)
            let file = directory.appending(path: "settings-\(name)-\(appearance == .aqua ? "light" : "dark").png")
            guard await write(tab.frame(width: 480), title: title, to: file) else { fail(#line) }
        }
    }

    private static func write(_ view: some View, title: String, to output: URL) async -> Bool {
        let window = UnconstrainedWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.title = title
        return await write(window, to: output)
    }

    private static func write(_ window: NSWindow, to output: URL) async -> Bool {
        window.appearance = NSApp.appearance
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(1))
        guard !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) else { fail(#line) }
        guard let image = image(of: window),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return false }
        window.orderOut(nil)
        return (try? png.write(to: output)) != nil
    }

    // cacheDisplay skips Liquid Glass; CGWindowListCreateImage is SDK-obsoleted but still exported and captures own windows without Screen Recording.
    private static func image(of window: NSWindow) -> CGImage? {
        typealias CreateImage = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: CreateImage.self)
        return create(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution])?.takeRetainedValue()
    }

    private static func fail(_ line: Int) -> Never {
        FileHandle.standardError.write(Data("snapshot failed at line \(line)\n".utf8))
        exit(1)
    }
}

private final class UnconstrainedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
#endif
