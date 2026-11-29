import AppIntents
import HapticCore

struct PlayHapticIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Haptic"
    static let description = IntentDescription("Plays a haptic on your MX Master 4 when it’s connected, otherwise on your trackpad.")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Haptic", default: .tap)
    var haptic: HapticName

    @Parameter(title: "Device", description: "Leave empty to let Haptic choose.")
    var device: HapticDevice?

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$haptic)") {
            \.$device
        }
    }

    func perform() async throws -> some IntentResult {
        guard let haptic = Haptic(rawValue: haptic.rawValue) else { return .result() }
        await forward(haptic, on: device.flatMap { DeviceKind(rawValue: $0.rawValue) })
        return .result()
    }
}

struct HapticShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayHapticIntent(), phrases: ["Play a haptic with \(.applicationName)"], shortTitle: "Play Haptic", systemImageName: "sensor.radiowaves.left.and.right")
    }
}

// The App Intents metadata extractor can't read enums from another module, so these mirror Haptic and DeviceKind.
enum HapticName: String, AppEnum {
    case tap, click, bump, notify, attention, success, failure, warning, ring, celebrate

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Haptic"
    static let caseDisplayRepresentations: [HapticName: DisplayRepresentation] = [
        .tap: DisplayRepresentation(title: "Tap", subtitle: "Lightest acknowledgement"),
        .click: DisplayRepresentation(title: "Click", subtitle: "A discrete step happened"),
        .bump: DisplayRepresentation(title: "Bump", subtitle: "Something went away"),
        .notify: DisplayRepresentation(title: "Notify", subtitle: "Something arrived"),
        .attention: DisplayRepresentation(title: "Attention", subtitle: "Waiting for you"),
        .success: DisplayRepresentation(title: "Success", subtitle: "Finished"),
        .failure: DisplayRepresentation(title: "Failure", subtitle: "Failed"),
        .warning: DisplayRepresentation(title: "Warning", subtitle: "Needs care soon"),
        .ring: DisplayRepresentation(title: "Ring", subtitle: "Keeps going"),
        .celebrate: DisplayRepresentation(title: "Celebrate", subtitle: "Something good and big"),
    ]
}

enum HapticDevice: String, AppEnum {
    case mouse, trackpad

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
    static let caseDisplayRepresentations: [HapticDevice: DisplayRepresentation] = [
        .mouse: "Mouse",
        .trackpad: "Trackpad",
    ]
}
