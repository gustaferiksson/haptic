import SwiftUI

struct TriggersSettings: View {
    var claudeSettings = claudeSettingsFile
    var cli = bundledCommandLineTool.path
    @AppStorage("switchingSpaces") private var switchingSpaces = true

    var body: some View {
        Form {
            Toggle("Switching Spaces", isOn: $switchingSpaces)
            if FileManager.default.fileExists(atPath: claudeSettings.deletingLastPathComponent().path) {
                Section {
                    ClaudeCodeRow(settings: claudeSettings, cli: cli)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}
