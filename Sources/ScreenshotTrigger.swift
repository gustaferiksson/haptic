import Foundation

@MainActor
final class ScreenshotTrigger {
    private let query: NSMetadataQuery
    private var observer: (any NSObjectProtocol)?

    init(query: NSMetadataQuery, center: NotificationCenter, output: TriggerOutput) {
        self.query = query
        observer = center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { notification in
            guard (notification.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [Any])?.isEmpty == false else { return }
            MainActor.assumeIsolated { output.fire(.click, for: .screenshots) }
        }
    }
}
