import SwiftUI

enum SettingsTab: String {
    case general, devices, triggers
}

struct SettingsView: View {
    let haptics: Haptics
    let bridge: Bridge
    @AppStorage("settingsTab") private var tab = SettingsTab.devices

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralSettings(haptics: haptics)
            }
            Tab("Devices", systemImage: "computermouse", value: .devices) {
                DevicesSettings(haptics: haptics, bridge: bridge)
            }
            Tab("Triggers", systemImage: "bolt", value: .triggers) {
                TriggersSettings()
            }
        }
        .frame(width: 480)
        .onAppear {
            #if DEBUG
            guard Snapshots.output == nil else { return }
            #endif
            Task { await haptics.refresh() }
            // Without a Dock icon, macOS leaves the menu bar blank after a Space switch while Settings is key.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        .task {
            // Keyboard navigation otherwise puts a focus ring on the first toolbar tab whenever Settings opens.
            NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }?.makeFirstResponder(nil)
        }
        .onDisappear {
            #if DEBUG
            guard Snapshots.output == nil else { return }
            #endif
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
