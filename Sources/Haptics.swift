import AppKit
import HapticCore
import ServiceManagement

@Observable @MainActor
final class Haptics {
    var paused = UserDefaults.standard.bool(forKey: "paused")
    var status: Status?
    var mouseConnected = false
    var needsApproval = false

    var statusLine: String {
        guard let target = status?.target else { return "No haptic device" }
        if target == .mouse { return "Using MX Master 4" }
        return "Using \(trackpad?.detail ?? "Trackpad")"
    }

    var trackpad: DeviceStatus? {
        status?.devices.first { $0.kind == .trackpad }
    }

    func start() async {
        await player.setPaused(paused)
        await refresh()
        for await _ in monitor.changes {
            await refresh()
        }
    }

    func refresh() async {
        status = await player.status().status
        mouseConnected = monitor.devices.mouseConnected
        needsApproval = agent.status == .requiresApproval
    }

    func togglePaused() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "paused")
        Task { [paused] in await player.setPaused(paused) }
    }

    func test(_ kind: DeviceKind) {
        Task { _ = await player.test(on: kind) }
    }
}
