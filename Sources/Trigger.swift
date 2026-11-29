import AppKit
import HapticCore
import os

enum TriggerSection: String, CaseIterable {
    case desktop = "Desktop"
    case soundAndVideo = "Sound and Video"
    case power = "Power"
    case other = "Other"
}

enum Trigger: String, CaseIterable {
    case switchingSpaces, windowSnapping, screenshots, displays, volume, microphoneAndCamera, charger, lowBattery, calendar, disks

    var title: String {
        switch self {
        case .switchingSpaces: "Switching Spaces"
        case .windowSnapping: "Snapping a window"
        case .screenshots: "Taking a screenshot"
        case .displays: "Connecting a display"
        case .volume: "Changing the volume"
        case .microphoneAndCamera: "Using the microphone or camera"
        case .charger: "Connecting power"
        case .lowBattery: "Low battery"
        case .calendar: "Calendar events starting"
        case .disks: "Ejecting a disk"
        }
    }

    var section: TriggerSection {
        switch self {
        case .switchingSpaces, .windowSnapping, .screenshots, .displays: .desktop
        case .volume, .microphoneAndCamera: .soundAndVideo
        case .charger, .lowBattery: .power
        case .calendar, .disks: .other
        }
    }

    var isOnByDefault: Bool { self != .calendar && self != .disks }

    var needsBattery: Bool { self == .charger || self == .lowBattery }

    var repeatGap: Duration { self == .volume || self == .windowSnapping ? .zero : .seconds(2) }

    var isOn: Bool { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? isOnByDefault }
}

@MainActor
final class TriggerOutput {
    let isEnabled: (Trigger) -> Bool
    private let player: Player
    private var asleep = false
    private var quietUntil = ContinuousClock.now
    private var lastFired: [Trigger: [Haptic: ContinuousClock.Instant]] = [:]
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
        if let last = lastFired[trigger]?[haptic], now - last < trigger.repeatGap { return }

        lastFired[trigger, default: [:]][haptic] = now
        Logger(subsystem: "dev.gustaf.Haptic", category: "triggers").info("\(trigger.rawValue, privacy: .public) plays \(haptic.rawValue, privacy: .public)")
        Task { [player] in _ = await player.play(haptic, on: nil) }
    }
}
