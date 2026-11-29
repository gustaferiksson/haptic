import Foundation
import HapticCore
import ServiceManagement
import os

func registerAgentAndWake() {
    let log = Logger(subsystem: "dev.gustaf.Haptic", category: "agent")
    let service = SMAppService.agent(plistName: "dev.gustaf.Haptic.agent.plist")
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    do {
        try FileManager.default.createDirectory(atPath: supportDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    } catch {
        log.error("support directory: \(error, privacy: .public)")
    }

    if service.status != .enabled || UserDefaults.standard.string(forKey: "registeredBuild") != build {
        do {
            try service.register()
        } catch {
            log.error("register: \(error, privacy: .public)")
        }
        UserDefaults.standard.set(build, forKey: "registeredBuild")
    }

    if service.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
        return
    }
    guard service.status == .enabled else {
        log.error("agent status \(service.status.rawValue)")
        return
    }

    do {
        _ = try sendControlRequest(Request(cmd: .status))
    } catch {
        log.error("agent didn't answer: \(error, privacy: .public)")
    }
}
