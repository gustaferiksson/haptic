import Foundation
import HapticCore
import ServiceManagement
import os

func registerAgent() -> SMAppService.Status {
    let log = Logger(subsystem: "dev.gustaf.Haptic", category: "agent")
    let service = SMAppService.agent(plistName: "dev.gustaf.Haptic.agent.plist")
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    do {
        try FileManager.default.createDirectory(atPath: supportDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    } catch {
        log.error("support directory: \(error, privacy: .public)")
    }

    guard service.status != .enabled || UserDefaults.standard.string(forKey: "registeredBuild") != build else { return .enabled }

    do {
        try service.register()
    } catch {
        log.error("register: \(error, privacy: .public)")
    }
    UserDefaults.standard.set(build, forKey: "registeredBuild")
    return service.status
}
