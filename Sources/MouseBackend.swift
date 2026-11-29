import Foundation
import HapticCore
import os

actor MouseBackend: HapticBackend {
    private let socketPath: String
    private var connection: Int32?

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    func availability() -> Availability {
        guard let version = version() else { return .unavailable("The Logi Options+ bridge isn't running.") }
        return .available("MX Master 4 via HapticBridge \(version)")
    }

    func version() -> String? {
        guard let reply = request("hello"), reply.hasPrefix("ok HapticBridge ") else { return nil }
        return String(reply.dropFirst("ok HapticBridge ".count))
    }

    nonisolated func duration(of haptic: Haptic) -> Duration {
        haptic == .tap ? .milliseconds(150) : .milliseconds(750)
    }

    func play(_ haptic: Haptic, on trackpads: [UInt64]) {
        let reply = request(haptic.mouseWaveform)
        guard reply != "ok" else { return }
        Logger(subsystem: "dev.gustaf.Haptic", category: "mouse").error("bridge answered \(reply ?? "nothing", privacy: .public) to \(haptic.mouseWaveform, privacy: .public)")
    }

    private func request(_ line: String) -> String? {
        if let reply = exchange(line) { return reply }
        connection = try? connectUnixSocket(path: socketPath, timeout: 2)
        return exchange(line)
    }

    private func exchange(_ line: String) -> String? {
        guard let fd = connection else { return nil }
        if writeSocketLine(fd, line), let reply = readSocketLine(fd) { return reply }
        close(fd)
        connection = nil
        return nil
    }
}
