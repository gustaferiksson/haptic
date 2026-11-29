import Foundation
import ServiceManagement
import os

func registerAgent() -> SMAppService.Status {
    let service = SMAppService.agent(plistName: "dev.gustaf.Haptic.agent.plist")
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    guard service.status != .enabled || UserDefaults.standard.string(forKey: "registeredBuild") != build else { return .enabled }

    do {
        try service.register()
    } catch {
        Logger(subsystem: "dev.gustaf.Haptic", category: "agent").error("register: \(error, privacy: .public)")
    }
    UserDefaults.standard.set(build, forKey: "registeredBuild")
    return service.status
}
