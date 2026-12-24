import HapticCore
import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Bindable var haptics: Haptics
    @Environment(AppUpdater.self) private var updater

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
                Toggle("Show menu bar icon", isOn: $haptics.showsMenuBarIcon)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("When hidden, open Haptic again to show Settings.")
            }

            Section {
                LabeledContent {
                    Image(systemName: "switch.2")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                } label: {
                    Text("Add a Haptics control")
                    Text("Open Control Center, choose Edit Controls, then add Haptics to turn them on or off from Control Center or the menu bar.")
                }
            } header: {
                Text("Control Center")
            }

            Section("Updates") {
                LabeledContent("Version", value: AppUpdater.currentVersion)
                HStack(spacing: 8) {
                    updateStatus
                    Spacer()
                    if updater.isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(updater.status == .checking ? "Checking" : "Downloading")
                    }
                    if let staged = updater.staged {
                        Button("Install Haptic \(staged.version) and Relaunch", action: updater.installAndRelaunch)
                    } else {
                        Button("Check for Updates") { updater.check(.manual) }
                            .disabled(updater.isBusy)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var updateStatus: some View {
        if updater.status == .checking {
            Text("Checking for updates…").font(.callout).foregroundStyle(.secondary)
        } else if updater.status == .downloading {
            Text("Downloading the update…").font(.callout).foregroundStyle(.secondary)
        } else if case .upToDate(let version) = updater.status {
            Text("Haptic \(version) is the latest version.").font(.callout).foregroundStyle(.secondary)
        } else if case .ready(let version) = updater.status {
            Text("Haptic \(version) is ready to install.").font(.callout)
        } else if case .blocked(let message) = updater.status {
            Text(message).font(.callout).foregroundStyle(.orange)
        } else if case .failed(let message) = updater.status {
            Text(message).font(.callout).foregroundStyle(.red)
        }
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