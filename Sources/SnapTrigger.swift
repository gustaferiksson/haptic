import Foundation

let spacesBundleIdentifier = "dev.gustaf.Spaces"

@MainActor
final class SnapTrigger {
    private var observer: (any NSObjectProtocol)?

    init(center: NotificationCenter, output: TriggerOutput) {
        observer = center.addObserver(forName: Notification.Name("dev.gustaf.Spaces.windowSnapped"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { output.fire(.bump, for: .windowSnapping) }
        }
    }
}
