import Foundation
import HapticCore
import os

func playURL(_ url: URL) {
    let device = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "device" }?.value
    guard url.scheme == "haptic", url.host() == "play", url.pathComponents.count == 2,
          let haptic = Haptic(rawValue: url.lastPathComponent),
          device == nil || DeviceKind(rawValue: device ?? "") != nil
    else {
        Logger(subsystem: "dev.gustaf.Haptic", category: "url").error("ignored \(url.absoluteString, privacy: .public)")
        return
    }
    Task { await forward(haptic, on: device.flatMap(DeviceKind.init(rawValue:))) }
}

func forward(_ haptic: Haptic, on device: DeviceKind?) async {
    if servesAgent {
        _ = await player.play(haptic, on: device)
        return
    }
    let arguments = ["play", haptic.rawValue] + (device.map { ["--device", $0.rawValue] } ?? []) + ["--quiet"]
    await Task.detached { _ = runTool(bundledCommandLineTool.path, arguments) }.value
}
