import AppKit
import HapticCore
import os
import ServiceManagement

let monitor = DeviceMonitor()

let player = Player(
    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
    mouse: MouseBackend(socketPath: bridgeSocketPath),
    trackpad: TrackpadBackend(),
    devices: { monitor.devices }
)

@main
enum Main {
    static let log = Logger(subsystem: "dev.gustaf.Haptic", category: "launch")

    @MainActor
    static func main() {
        signal(SIGPIPE, SIG_IGN)

        let environment = ProcessInfo.processInfo.environment
        guard environment["XPC_SERVICE_NAME"] == agentLabel || environment["HAPTIC_SUPPORT_DIR"] != nil else {
            handOffToAgent()
            return
        }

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

    private static func handOffToAgent() {
        let status = registerAgent()
        if status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        guard status == .enabled else {
            log.error("agent status \(status.rawValue)")
            return
        }

        if !runTool("/bin/launchctl", ["kickstart", "gui/\(getuid())/\(agentLabel)"]) {
            log.error("launchctl kickstart \(agentLabel, privacy: .public) failed")
        }
    }

    @MainActor
    private static func serve(listener: Int32) {
        log.info("serving \(Bundle.main.bundleIdentifier ?? "no bundle", privacy: .public) as pid \(getpid())")
        let server = ControlServer(listener: listener, player: player)
        withExtendedLifetime(server) { HapticApp.main() }
    }
}
