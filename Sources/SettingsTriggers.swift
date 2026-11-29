import SwiftUI

struct TriggersSettings: View {
    @AppStorage("switchingSpaces") private var switchingSpaces = true

    var body: some View {
        Form {
            Toggle("Switching Spaces", isOn: $switchingSpaces)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}
