import AppKit
import HapticCore
import ServiceManagement
import WidgetKit

@Observable @MainActor
final class Haptics {
    static let shared = Haptics()

    var paused = UserDefaults.standard.bool(forKey: "paused")
    var showsMenuBarIcon = UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsMenuBarIcon, forKey: "showMenuBarIcon") }
    }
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
        updateControl()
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

    func setPaused(_ paused: Bool) {
        guard paused != self.paused else { return }

        self.paused = paused
        UserDefaults.standard.set(paused, forKey: "paused")
        updateControl()
        Task { await player.setPaused(paused) }
    }

    private func updateControl() {
        UserDefaults(suiteName: HapticDefaults.suiteName)?.set(!paused, forKey: HapticDefaults.isOnKey)
        ControlCenter.shared.reloadControls(ofKind: HapticDefaults.controlKind)
    }
}
