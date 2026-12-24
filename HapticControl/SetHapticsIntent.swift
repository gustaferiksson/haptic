import AppIntents

// A foreground mode cannot run in an extension, so the system runs this in the app, launching it if needed.
struct SetHapticsIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Turn Haptics On or Off"
    static let supportedModes: IntentModes = .foreground(.dynamic)

    @Parameter(title: "On")
    var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
#if HAPTIC_CONTROL_EXTENSION
        throw CocoaError(.featureUnsupported)
#else
        Haptics.shared.setPaused(!value)
        if value, !servesAgent { _ = await startAgent(launchedBy: .cli) }
#endif
        return .result()
    }
}
