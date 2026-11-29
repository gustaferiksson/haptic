import AppKit
import os

enum BridgeState {
    case checking, optionsNotInstalled, serviceNotRunning, notInstalled, starting, didNotLoad, ready
}

@Observable @MainActor
final class Bridge {
    static let link = URL(filePath: NSHomeDirectory()).appending(path: "Library/Application Support/Logi/LogiPluginService/Plugins/HapticBridge.link")
    static let log = URL(filePath: NSHomeDirectory()).appending(path: "Library/Application Support/Logi/LogiPluginService/Logs/plugin_logs/HapticBridge.log")
    static let optionsApp = URL(filePath: "/Applications/logioptionsplus.app")
    static let optionsDownload = URL(string: "https://www.logitech.com/software/logi-options-plus.html")!

    var state = BridgeState.checking {
        didSet {
            guard state != oldValue else { return }
            Logger(subsystem: "dev.gustaf.Haptic", category: "bridge").info("state \(String(describing: self.state), privacy: .public)")
        }
    }
    var linked = false
    var canConnect = Bundle.main.bundlePath.hasPrefix("/Applications/")

    private let mouse: MouseBackend
    private let bundled = Bundle.main.bundlePath + "/Contents/Resources/HapticBridge/"
    private var reloadedForVersion = false
    private var refreshing = false
    private var observation: NSKeyValueObservation?

    init(mouse: MouseBackend) {
        self.mouse = mouse
    }

    func watch(onRefresh: @escaping @MainActor () async -> Void) async {
        if canConnect, FileManager.default.fileExists(atPath: Self.link.path), (try? String(contentsOf: Self.link, encoding: .utf8)) != bundled + "\n" {
            await connect()
        }
        observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in
                await self?.refresh()
                await onRefresh()
            }
        }

        var delay = 1
        while !Task.isCancelled {
            await refresh()
            await onRefresh()
            let ready = state == .ready
            try? await Task.sleep(for: .seconds(ready ? 30 : delay))
            delay = ready ? 1 : min(delay * 2, 30)
        }
    }

    func refresh() async {
        guard state != .starting, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        linked = FileManager.default.fileExists(atPath: Self.link.path)
        guard FileManager.default.fileExists(atPath: "/Applications/Utilities/LogiPluginService.app") else { return state = .optionsNotInstalled }

        let version = linked ? await mouse.version() : nil
        let serviceRunning = version != nil || !NSRunningApplication.runningApplications(withBundleIdentifier: "com.logi.pluginservice").isEmpty
        guard serviceRunning else { return state = .serviceNotRunning }
        guard linked else { return state = .notInstalled }
        guard let version else {
            guard state != .didNotLoad else { return }
            state = .starting
            if await answersWithinFiveSeconds() { return state = .ready }
            return await reload()
        }
        state = .ready
        guard !reloadedForVersion, let bundledVersion, version != bundledVersion else { return }

        Logger(subsystem: "dev.gustaf.Haptic", category: "bridge").info("bridge \(version, privacy: .public) differs from bundled \(bundledVersion, privacy: .public), reloading")
        reloadedForVersion = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.open(URL(string: "loupedeck:plugin/HapticBridge/reload")!, configuration: configuration)
    }

    func connect() async {
        let plugins = Self.link.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: plugins.appending(path: "HapticSpike.link"))
        do {
            try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
            try (bundled + "\n").write(to: Self.link, atomically: true, encoding: .utf8)
        } catch {
            Logger(subsystem: "dev.gustaf.Haptic", category: "bridge").error("write link: \(error, privacy: .public)")
            state = .didNotLoad
            return
        }
        linked = true
        await reload()
    }

    func reload() async {
        state = .starting
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.open(URL(string: "loupedeck:plugin/HapticBridge/reload")!, configuration: configuration)
        state = await answersWithinFiveSeconds() ? .ready : .didNotLoad
    }

    private func answersWithinFiveSeconds() async -> Bool {
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(250))
            if await mouse.version() != nil { return true }
        }
        return false
    }

    private var bundledVersion: String? {
        let package = URL(filePath: bundled).appending(path: "metadata/LoupedeckPackage.yaml")
        guard let yaml = try? String(contentsOf: package, encoding: .utf8) else { return nil }
        return yaml.split(separator: "\n").first { $0.hasPrefix("version: ") }.map { String($0.dropFirst("version: ".count)) }
    }
}
