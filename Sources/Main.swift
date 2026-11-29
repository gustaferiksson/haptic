import AppKit
import HapticCore
import os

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
            registerAgentAndWake()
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

    @MainActor
    private static func serve(listener: Int32) {
        log.info("serving \(Bundle.main.bundleIdentifier ?? "no bundle", privacy: .public) as pid \(getpid())")
        let server = ControlServer(listener: listener, player: player)
        withExtendedLifetime(server) { HapticApp.main() }
    }
}
