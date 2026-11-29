public enum Haptic: String, CaseIterable, Codable, Sendable {
    case tap, click, bump, notify, attention, success, failure, warning, ring, celebrate

    public var meaning: String {
        switch self {
        case .tap: "Lightest acknowledgement"
        case .click: "A discrete step happened"
        case .bump: "Something went away"
        case .notify: "Something arrived"
        case .attention: "Waiting for you"
        case .success: "Finished"
        case .failure: "Failed"
        case .warning: "Needs care soon"
        case .ring: "Keeps going (long)"
        case .celebrate: "Something good and big"
        }
    }

    public var mouseWaveform: String {
        switch self {
        case .tap: "subtle_collision"
        case .click: "sharp_state_change"
        case .bump: "damp_collision"
        case .notify: "happy_alert"
        case .attention: "knock"
        case .success: "completed"
        case .failure: "angry_alert"
        case .warning: "mad"
        case .ring: "ringing"
        case .celebrate: "firework"
        }
    }
}

public enum DeviceKind: String, CaseIterable, Codable, Sendable {
    case mouse, trackpad
}
