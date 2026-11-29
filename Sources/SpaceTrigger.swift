import AppKit
import os

@MainActor
final class SpaceTrigger {
    private let player: Player
    private let settle: Duration
    private let isEnabled: () -> Bool
    private var quietUntil: ContinuousClock.Instant
    private var lastFired: ContinuousClock.Instant?
    private var observers: [any NSObjectProtocol] = []

    init(center: NotificationCenter, player: Player, settle: Duration = .seconds(2), isEnabled: @escaping () -> Bool) {
        self.player = player
        self.settle = settle
        self.isEnabled = isEnabled
        quietUntil = .now + settle
        observers = [
            center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.spaceChanged() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.quietUntil = .now + settle }
            },
        ]
    }

    private func spaceChanged() {
        let received = ContinuousClock.now
        guard isEnabled(), received >= quietUntil else { return }
        if let lastFired, received - lastFired < .milliseconds(200) { return }

        lastFired = received
        Task { [player] in
            let response = await player.play(.click, on: nil)
            Logger(subsystem: "dev.gustaf.Haptic", category: "spaces").info("space change answered \(response.ok ? "ok" : response.error?.rawValue ?? "error", privacy: .public) \(Int((ContinuousClock.now - received) / .microseconds(1))) µs after the notification")
        }
    }
}
