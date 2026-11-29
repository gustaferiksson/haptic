import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let haptics: Haptics
    let bridge: Bridge
    @State private var confirmingConnect = false
    @AppStorage("switchingSpaces") private var switchingSpaces = true

    var body: some View {
        let trackpad = haptics.status?.devices.first { $0.kind == .trackpad }

        Form {
            Section {
                LabeledContent {
                    mouseActions
                } label: {
                    Text("MX Master 4")
                    Text(mouseState)
                }
                LabeledContent {
                    if trackpad?.available == true {
                        Button("Test") { Task { _ = await player.playIgnoringPause(.click, on: .trackpad) } }
                    }
                } label: {
                    Text("Trackpad")
                    Text(trackpad?.detail ?? "Checking…")
                }
            } header: {
                Text("Devices")
            } footer: {
                Text("Haptic plays on your mouse when it’s connected, otherwise on your trackpad. Strength follows Logi Options+ and Trackpad settings.")
                if bridge.state == .ready && haptics.mouseConnected {
                    Text("Didn’t feel it? Check Logi Options+ › MX Master 4 › Haptic Feedback.")
                }
            }

            Section("Triggers") {
                Toggle("Switching Spaces", isOn: $switchingSpaces)
            }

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
            } footer: {
                Text("Haptic \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .alert("Connect Haptic to Logi Options+?", isPresented: $confirmingConnect) {
            Button("Connect") { Task { await bridge.connect() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Haptic adds HapticBridge.link to the Logi Options+ plug-ins folder, then asks Logi Options+ to load the bridge from inside Haptic.")
        }
        .onAppear {
            #if DEBUG
            guard Snapshots.output == nil else { return }
            #endif
            Task { await haptics.refresh() }
            // Without a Dock icon, macOS leaves the menu bar blank after a Space switch while Settings is key.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        .onDisappear {
            #if DEBUG
            guard Snapshots.output == nil else { return }
            #endif
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private var mouseState: String {
        if bridge.state == .checking { return "Checking…" }
        if bridge.state == .optionsNotInstalled { return "Logi Options+ isn’t installed." }
        if bridge.state == .serviceNotRunning { return "Logi Options+ isn’t running." }
        if bridge.state == .notInstalled, !bridge.canConnect { return "Move Haptic to the Applications folder to use your mouse." }
        if bridge.state == .notInstalled { return "Connect Haptic to Logi Options+ to use your mouse." }
        if bridge.state == .starting { return "Starting the Logi Options+ bridge…" }
        if bridge.state == .didNotLoad { return "The Logi Options+ bridge didn’t start." }
        if !haptics.mouseConnected { return "MX Master 4 isn’t connected. Haptics play on the trackpad." }
        return "Ready"
    }

    @ViewBuilder private var mouseActions: some View {
        if bridge.state == .optionsNotInstalled {
            Button("Get Logi Options+…") { NSWorkspace.shared.open(Bridge.optionsDownload) }
        } else if bridge.state == .serviceNotRunning {
            Button("Open Logi Options+") { NSWorkspace.shared.openApplication(at: Bridge.optionsApp, configuration: NSWorkspace.OpenConfiguration()) }
        } else if bridge.state == .notInstalled {
            Button("Connect…") { confirmingConnect = true }
                .disabled(!bridge.canConnect)
        } else if bridge.state == .starting || bridge.state == .checking {
            ProgressView()
                .controlSize(.small)
        } else if bridge.state == .didNotLoad {
            HStack(spacing: 8) {
                Button("Show Log") { NSWorkspace.shared.open(Bridge.log) }
                Button("Try Again") { Task { await bridge.reload() } }
            }
        } else if haptics.mouseConnected {
            Button("Test") { Task { _ = await player.playIgnoringPause(.click, on: .mouse) } }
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
        return "Run haptic in Terminal and scripts."
    }

    private func install() {
        failure = installCommandLineTool()
        haptics.commandLineTool = commandLineToolState()
    }
}
