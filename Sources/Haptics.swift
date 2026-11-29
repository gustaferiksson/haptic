import AppKit
import HapticCore
import ServiceManagement

@Observable @MainActor
final class Haptics {
    var paused = UserDefaults.standard.bool(forKey: "paused")
    var status: Status?
    var mouseConnected = false
    var needsApproval = false
    var commandLineTool = CommandLineToolState.notInstalled

    var deviceName: String {
        guard let target = status?.target else { return "No haptic device" }
        if target == .mouse { return "MX Master 4" }
        return status?.devices.first { $0.kind == .trackpad }?.detail ?? "Trackpad"
    }

    func start() async {
        await refresh()
        for await _ in monitor.changes {
            await refresh()
        }
    }

    func refresh() async {
        status = await player.status().status
        mouseConnected = monitor.devices.mouseConnected
        needsApproval = agent.status == .requiresApproval
        updateCommandLineTool()
    }

    func updateCommandLineTool() {
        if commandLineToolState() == .stale, FileManager.default.isWritableFile(atPath: (commandLineToolLink as NSString).deletingLastPathComponent) {
            _ = installCommandLineTool()
        }
        let tool = commandLineToolState()
        guard tool != commandLineTool else { return }

        commandLineTool = tool
        keepClaudeHooksCurrent()
    }

    func togglePaused() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "paused")
        Task { [paused] in await player.setPaused(paused) }
    }
}
