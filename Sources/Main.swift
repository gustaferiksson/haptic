import AppKit
import HapticCore
import os
import ServiceManagement

let player = Player(
    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
    backends: [MouseBackend(socketPath: bridgeSocketPath)]
)

@main
enum Main {
    static let log = Logger(subsystem: "dev.gustaf.Haptic", category: "launch")

    @MainActor
    static func main() {
        signal(SIGPIPE, SIG_IGN)

        if ProcessInfo.processInfo.environment["HAPTIC_SUPPORT_DIR"] != nil {
            do {
                serve(listener: try listenUnixSocket(path: controlSocketPath))
            } catch {
                log.error("listen on \(controlSocketPath, privacy: .public): errno \(error.code)")
            }
            return
        }

        let fds = UnsafeMutablePointer<UnsafeMutablePointer<Int32>>.allocate(capacity: 1)
        defer { fds.deallocate() }
        var count = 0
        let result = launch_activate_socket("Control", fds, &count)
        if result == ESRCH {
            handOffToAgent()
            return
        }
        guard result == 0, count > 0 else {
            log.error("launch_activate_socket: \(result)")
            return
        }

        let listener = fds.pointee[0]
        free(fds.pointee)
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

        do {
            _ = try sendControlRequest(Request(cmd: .status))
        } catch {
            log.error("agent didn't answer: \(error, privacy: .public)")
        }
    }

    @MainActor
    private static func serve(listener: Int32) {
        log.info("serving \(Bundle.main.bundleIdentifier ?? "no bundle", privacy: .public) as pid \(getpid())")
        let server = ControlServer(listener: listener, player: player)
        withExtendedLifetime(server) { HapticApp.main() }
    }
}
