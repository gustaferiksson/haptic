import AppKit

@MainActor
final class DiskTrigger {
    private var observer: (any NSObjectProtocol)?

    init(center: NotificationCenter, output: TriggerOutput) {
        observer = center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { notification in
            guard let volume = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
                  volume.deletingLastPathComponent().path == "/Volumes",
                  !volume.lastPathComponent.hasPrefix(".")
            else { return }
            MainActor.assumeIsolated { output.fire(.bump, for: .disks) }
        }
    }
}
