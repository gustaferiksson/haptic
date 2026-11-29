import SwiftUI

struct HapticsRow: View {
    let haptics: Haptics
    let highlight: MenuHighlight

    var body: some View {
        MenuRow(isHighlighted: highlight.item == StatusMenu.hapticsItem) {
            BadgeRow(
                symbol: menuBarSymbol,
                tint: .accentColor,
                title: "Haptics",
                subtitle: haptics.paused ? "Paused" : "On · \(haptics.deviceName)",
                isOn: !haptics.paused
            )
        }
    }
}

struct ProblemRow: View {
    let title: String
    let highlight: MenuHighlight

    var body: some View {
        MenuRow(isHighlighted: highlight.item == StatusMenu.problemItem) {
            BadgeRow(symbol: "exclamationmark.triangle.fill", tint: .secondary, title: title, subtitle: "Open Haptic Settings to fix", isOn: false)
        }
    }
}

private struct BadgeRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .frame(width: 20, height: 16)
                .foregroundStyle(isOn ? Color.white : .primary)
                .frame(width: StatusMenu.badgeSize, height: StatusMenu.badgeSize)
                .background(isOn ? tint : .primary.opacity(0.1), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct MenuRow<Content: View>: View {
    let isHighlighted: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .foregroundStyle(isHighlighted ? Color(nsColor: .selectedMenuItemTextColor) : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHighlighted ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: .rect(cornerRadius: 8))
            .padding(.horizontal, 5)
            .frame(width: StatusMenu.width)
    }
}
