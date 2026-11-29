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

    public var trackpadPulses: [(id: Int32, gap: Int)] {
        switch self {
        case .tap: [(1, 0)]
        case .click: [(6, 0)]
        case .bump: [(5, 0)]
        case .notify: [(1, 0), (5, 100)]
        case .attention: [(6, 0), (6, 180)]
        case .success: [(5, 0), (6, 120)]
        case .failure: [(6, 0), (6, 90), (6, 90)]
        case .warning: [(16, 0), (16, 90), (16, 90)]
        case .ring: [(16, 0)] + Array(repeating: (16, 90), count: 5)
        case .celebrate: [(2, 0), (2, 90), (2, 90), (6, 150)]
        }
    }
}

public enum DeviceKind: String, CaseIterable, Codable, Sendable {
    case mouse, trackpad
}
