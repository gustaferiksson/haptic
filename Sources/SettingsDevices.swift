import SwiftUI

struct DevicesSettings: View {
    let haptics: Haptics
    let bridge: Bridge
    @State private var confirmingConnect = false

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
            } footer: {
                Text("Haptic plays on your mouse when it’s connected, otherwise on your trackpad. Strength follows Logi Options+ and Trackpad settings.")
                if bridge.state == .ready && haptics.mouseConnected {
                    Text("Didn’t feel it? Check Logi Options+ › MX Master 4 › Haptic Feedback.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .alert("Connect Haptic to Logi Options+?", isPresented: $confirmingConnect) {
            Button("Connect") { Task { await bridge.connect() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Haptic adds HapticBridge.link to the Logi Options+ plug-ins folder, then asks Logi Options+ to load the bridge from inside Haptic.")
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
