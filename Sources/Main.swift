import AppKit
import HapticCore
import os

let monitor = DeviceMonitor()

let mouse = MouseBackend(socketPath: bridgeSocketPath)

let servesAgent = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == agentLabel || ProcessInfo.processInfo.environment["HAPTIC_SUPPORT_DIR"] != nil

let player = Player(
    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
    paused: UserDefaults.standard.bool(forKey: "paused"),
    mouse: mouse,
    trackpad: TrackpadBackend(),
    devices: { monitor.devices },
    isOn: { UserDefaults.standard.object(forKey: "device.\($0.rawValue)") as? Bool ?? true }
)

@main
enum Main {
    static let log = Logger(subsystem: "dev.gustaf.Haptic", category: "launch")

    @MainActor
    static func main() {
        signal(SIGPIPE, SIG_IGN)

        #if DEBUG
        if let output = Snapshots.output {
            Task { await Snapshots.capture(to: output) }
            NSApplication.shared.run()
        }
        #endif

        if CommandLine.arguments.contains(startAgentArgument) { handOff(launchedBy: .cli) }
        guard servesAgent else { handOffLaunch() }

        if let live = try? connectUnixSocket(path: controlSocketPath, timeout: 1) {
            close(live)
            log.info("another copy already serves \(controlSocketPath, privacy: .public)")
            return
        }

        let listener: Int32
        do {
            try FileManager.default.createDirectory(atPath: supportDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            listener = try listenUnixSocket(path: controlSocketPath)
        } catch {
            log.error("listen on \(controlSocketPath, privacy: .public): \(error, privacy: .public)")
            return
        }
        serve(listener: listener)
    }

    private static func handOff(launchedBy launcher: Launcher) -> Never {
        Task { exit(await startAgent(launchedBy: launcher)) }
        dispatchMain()
    }

    @MainActor
    private static func handOffLaunch() -> Never {
        let delegate = LaunchDelegate()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApp.run() }
        exit(0)
    }

    @MainActor
    private static func serve(listener: Int32) {
        log.info("serving \(Bundle.main.bundleIdentifier ?? "no bundle", privacy: .public) as pid \(getpid())")
        let server = ControlServer(listener: listener, player: player) { await showSettingsWindow() }
        withExtendedLifetime(server) { HapticApp.main() }
    }
}
