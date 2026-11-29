import AppKit
import HapticCore
import ServiceManagement
import os

enum Launcher {
    case user, cli
}

@MainActor let agent = SMAppService.agent(plistName: "dev.gustaf.Haptic.agent.plist")
private let log = Logger(subsystem: "dev.gustaf.Haptic", category: "agent")

@MainActor
func startAgent(launchedBy launcher: Launcher) async -> Int32 {
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    if agent.status != .requiresApproval, agent.status != .enabled || launchdJobBuild() != build {
        await register(build: build)
    }

    if agent.status == .requiresApproval {
        if launcher == .user { SMAppService.openSystemSettingsLoginItems() }
        return needsApprovalExitCode
    }
    guard agent.status == .enabled, runTool("/bin/launchctl", ["kickstart", "gui/\(getuid())/\(agentLabel)"]) == 0 else {
        log.error("agent status \(agent.status.rawValue), kickstart failed")
        return 1
    }

    if launcher == .user {
        for _ in 0..<100 {
            if let fd = try? connectUnixSocket(path: controlSocketPath, timeout: 1) {
                close(fd)
                break
            }
            usleep(50_000)
        }
        _ = try? sendControlRequest(Request(cmd: .settings))
    }
    return 0
}

// A copy LaunchServices started for a URL or an intent forwards it through the CLI and stays quiet; a user's launch opens Settings in the agent.
@MainActor
final class LaunchDelegate: NSObject, NSApplicationDelegate {
    private var openedURL = false

    func application(_ application: NSApplication, open urls: [URL]) {
        openedURL = true
        urls.forEach(playURL)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool != false, !openedURL else {
            Task {
                try? await Task.sleep(for: .seconds(10))
                exit(0)
            }
            return
        }
        Task { exit(await startAgent(launchedBy: .user)) }
    }
}

@MainActor
private func register(build: String) async {
    do {
        if agent.status == .enabled { try await agent.unregister() }
        try agent.register()
        guard launchdJobBuild() != build else { return }

        log.error("register kept launchd job build \(launchdJobBuild() ?? "none", privacy: .public), booting it out")
        _ = runTool("/bin/launchctl", ["bootout", "gui/\(getuid())/\(agentLabel)"])
        try agent.register()
    } catch {
        log.error("register: \(error, privacy: .public)")
    }
}

private func launchdJobBuild() -> String? {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/launchctl")
    process.arguments = ["print", "gui/\(getuid())/\(agentLabel)"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }

    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return text.split(separator: "\n").first { $0.contains("parent bundle version = ") }?.components(separatedBy: "= ").last
}
