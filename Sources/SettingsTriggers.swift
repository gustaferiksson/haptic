import EventKit
import SwiftUI

struct TriggersSettings: View {
    var triggers = Trigger.allCases.filter {
        (!$0.needsBattery || hasBattery) && ($0 != .windowSnapping || NSWorkspace.shared.urlForApplication(withBundleIdentifier: spacesBundleIdentifier) != nil)
    }
    var calendarAccess = EKEventStore.authorizationStatus(for: .event)
    var claudeSettings = claudeSettingsFile
    var cli = claudeHooksCommandLineTool()

    var body: some View {
        Form {
            ForEach(TriggerSection.allCases, id: \.self) { section in
                let rows = triggers.filter { $0.section == section }
                if !rows.isEmpty {
                    Section(section.rawValue) {
                        ForEach(rows, id: \.self) { trigger in
                            if trigger == .calendar {
                                CalendarToggle(access: calendarAccess)
                            } else {
                                TriggerToggle(trigger: trigger)
                            }
                        }
                    }
                }
            }
            if FileManager.default.fileExists(atPath: claudeSettings.deletingLastPathComponent().path) {
                Section("Apps") {
                    ClaudeCodeRow(settings: claudeSettings, cli: cli)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TriggerToggle: View {
    let trigger: Trigger
    @AppStorage private var isOn: Bool

    init(trigger: Trigger) {
        self.trigger = trigger
        _isOn = AppStorage(wrappedValue: trigger.isOnByDefault, trigger.rawValue)
    }

    var body: some View {
        Toggle(trigger.title, isOn: $isOn)
    }
}

private struct CalendarToggle: View {
    @State var access: EKAuthorizationStatus
    @AppStorage(Trigger.calendar.rawValue) private var isOn = Trigger.calendar.isOnByDefault

    var body: some View {
        if access == .denied || access == .restricted {
            LabeledContent {
                Button("Open System Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                }
            } label: {
                Text(Trigger.calendar.title)
                Text("Calendar access is off.")
            }
        } else {
            Toggle(Trigger.calendar.title, isOn: Binding(get: { isOn }, set: turn))
        }
    }

    private func turn(_ on: Bool) {
        guard on, access != .fullAccess else { return isOn = on }
        Task {
            let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
            access = EKEventStore.authorizationStatus(for: .event)
            isOn = granted
        }
    }
}
