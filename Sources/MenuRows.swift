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

struct SwitchingSpacesRow: View {
    let highlight: MenuHighlight
    @AppStorage("switchingSpaces") private var switchingSpaces = true

    var body: some View {
        MenuRow(isHighlighted: highlight.item == StatusMenu.switchingSpacesItem) {
            HStack {
                Text("Switching Spaces")
                Spacer(minLength: 8)
                MenuSwitch(title: "Switching Spaces", isOn: switchingSpaces, isHighlighted: highlight.item == StatusMenu.switchingSpacesItem)
            }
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
                .frame(width: 14, height: 14)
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

// NSSwitch (behind SwiftUI's .switch style) draws its track grey whenever its window isn't key in the active app, which a status item's menu never is.
private struct MenuSwitch: View {
    let title: String
    let isOn: Bool
    let isHighlighted: Bool

    var body: some View {
        Capsule()
            .fill(track)
            .frame(width: 28, height: 16)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .padding(2)
            }
            .accessibilityRepresentation {
                Toggle(title, isOn: .constant(isOn))
            }
    }

    private var track: Color {
        if isHighlighted { return .white.opacity(isOn ? 0.5 : 0.2) }
        return isOn ? .accentColor : .primary.opacity(0.1)
    }
}
