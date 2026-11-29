import HapticCore
import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    let haptics: Haptics

    var body: some View {
        Form {
            Section {
                if haptics.needsApproval {
                    LabeledContent {
                        Button("Open System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    } label: {
                        Text("Haptic needs to run in the background.")
                        Text("Allow Haptic in Login Items & Extensions.")
                    }
                }
                CommandLineToolRow(haptics: haptics)
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CommandLineToolRow: View {
    let haptics: Haptics
    @State private var failure: String?
    @State private var confirmingReplace = false

    var body: some View {
        LabeledContent {
            if case .installed = haptics.commandLineTool {
                Text("Installed")
            } else if haptics.commandLineTool == .stale {
                Button("Update…", action: install)
            } else {
                Button("Install…") {
                    guard haptics.commandLineTool != .occupied else { return confirmingReplace = true }
                    install()
                }
            }
        } label: {
            Text("Command-line tool")
            Text(subtitle)
        }
        .alert("Replace the haptic command?", isPresented: $confirmingReplace) {
            Button("Replace") { install() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(commandLineToolLink) is a different haptic. Haptic replaces it with a link to its own.")
        }
    }

    private var subtitle: String {
        if let failure { return "Couldn’t install: \(failure)" }
        if case .installed(let path) = haptics.commandLineTool { return path }
        if haptics.commandLineTool == .occupied { return "A different haptic is at \(commandLineToolLink)." }
        if haptics.commandLineTool == .stale { return "\(commandLineToolLink) links to a copy of Haptic that moved." }
        return "Run haptic in Terminal and scripts."
    }

    private func install() {
        failure = installCommandLineTool()
        haptics.updateCommandLineTool()
    }
}