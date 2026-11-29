import Foundation

@MainActor
final class CalendarTrigger {
    private let output: TriggerOutput
    private let nextStart: @MainActor (Date) -> Date?
    private var timer: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []

    init(nextStart: @escaping @MainActor (Date) -> Date?, replanOn notifications: [(NotificationCenter, Notification.Name)], output: TriggerOutput) {
        self.output = output
        self.nextStart = nextStart
        observers = notifications.map { center, name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.plan() }
            }
        }
        plan()
    }

    private func plan(after date: Date = .now) {
        timer?.cancel()
        guard output.isEnabled(.calendar), let start = nextStart(date) else { return }

        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(start.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.output.fire(.attention, for: .calendar)
            self?.plan(after: start)
        }
    }
}
