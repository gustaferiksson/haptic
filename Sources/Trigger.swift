import AppKit
import HapticCore

enum Trigger: String, CaseIterable {
    case switchingSpaces, displays, charger, lowBattery, calendar, disks

    var title: String {
        switch self {
        case .switchingSpaces: "Switching Spaces"
        case .displays: "Connecting a display"
        case .charger: "Connecting power"
        case .lowBattery: "Low battery"
        case .calendar: "Calendar events starting"
        case .disks: "Ejecting a disk"
        }
    }

    var isOnByDefault: Bool { self != .calendar && self != .disks }

    var needsBattery: Bool { self == .charger || self == .lowBattery }

    var isOn: Bool { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? isOnByDefault }
}

@MainActor
final class TriggerOutput {
    let isEnabled: (Trigger) -> Bool
    private let player: Player
    private var asleep = false
    private var quietUntil = ContinuousClock.now
    private var lastFired: [Haptic: ContinuousClock.Instant] = [:]
    private var observers: [any NSObjectProtocol] = []

    init(center: NotificationCenter, player: Player, settle: Duration = .seconds(5), isEnabled: @escaping (Trigger) -> Bool) {
        self.player = player
        self.isEnabled = isEnabled
        let sleeps = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = true }
            }
        }
        let wakes = [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.asleep = false
                    self?.quietUntil = .now + settle
                }
            }
        }
        observers = sleeps + wakes
    }

    func fire(_ haptic: Haptic, for trigger: Trigger) {
        let now = ContinuousClock.now
        guard isEnabled(trigger), !asleep, now >= quietUntil else { return }
        if let last = lastFired[haptic], now - last < .seconds(2) { return }

        lastFired[haptic] = now
        Task { [player] in _ = await player.play(haptic, on: nil) }
    }
}
