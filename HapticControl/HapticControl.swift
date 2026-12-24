import AppIntents
import SwiftUI
import WidgetKit

@main
struct HapticControlBundle: WidgetBundle {
    var body: some Widget {
        HapticToggle()
    }
}

struct HapticToggle: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HapticDefaults.controlKind, provider: Provider()) { isOn in
            ControlWidgetToggle("Haptics", isOn: isOn, action: SetHapticsIntent()) { isOn in
                Label(isOn ? "On" : "Off", systemImage: "sensor.radiowaves.left.and.right")
            }
        }
        .displayName("Haptics")
        .description("Turn haptics on or off, for a meeting say.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { true }

        func currentValue() async throws -> Bool {
            UserDefaults(suiteName: HapticDefaults.suiteName)?.object(forKey: HapticDefaults.isOnKey) as? Bool ?? true
        }
    }
}
