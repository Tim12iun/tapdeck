import SwiftUI

/// Design tokens. Every view takes its colors, spacing, radii and type from here.
enum Theme {
    // Surfaces: warm greys, never bluish.
    static let background = Color(hex: 0x141414)
    static let surface = Color(hex: 0x1C1B1A)
    static let raised = Color(hex: 0x232221)
    static let raisedHigh = Color(hex: 0x2A2928)
    static let stroke = Color(hex: 0x32312F)

    // Text
    static let textPrimary = Color(hex: 0xF0EEE9)
    static let textSecondary = Color(hex: 0x8F8C86)
    static let textTertiary = Color(hex: 0x6B6964)

    // The single accent. Orange only ever means "active" or "main action".
    static let accent = Color(hex: 0xFF5A1F)
    // Muted red for errors, deleting and a running recording.
    static let danger = Color(hex: 0xC8483C)
    static let record = danger
    static let ok = textPrimary
    static let warning = danger

    /// Pad colors, chosen to stay distinguishable on the dark surface.
    static let padColors: [Color] = [
        Color(hex: 0xFF5A1F), Color(hex: 0xF5B83D), Color(hex: 0xB5D94C), Color(hex: 0x34C77B),
        Color(hex: 0x3CC8D9), Color(hex: 0x5B8DEF), Color(hex: 0x9B7BF0), Color(hex: 0xEE6FB3),
    ]

    static func padColor(_ index: Int) -> Color {
        padColors[((index % padColors.count) + padColors.count) % padColors.count]
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 16
}

enum TextStyle {
    static let title = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13, weight: .regular)
    static let label = Font.system(size: 12, weight: .medium)
    static let caption = Font.system(size: 11, weight: .regular)
    static let section = Font.system(size: 11, weight: .semibold)
    static let number = Font.system(size: 13, weight: .medium, design: .rounded).monospacedDigit()
    static let padNote = Font.system(size: 13, weight: .semibold, design: .rounded)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// Shared button look. Filled orange is reserved for the one main action of a view;
/// everything else is quiet and may carry an orange border or label when it is active.
struct DeckButtonStyle: ButtonStyle {
    var tint: Color = Theme.raised
    var foreground: Color = Theme.textPrimary
    var border: Color = Theme.stroke

    func makeBody(configuration: Configuration) -> some View {
        DeckButtonBody(configuration: configuration, tint: tint, foreground: foreground, border: border)
    }
}

private struct DeckButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color
    let foreground: Color
    let border: Color
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        // Hover is one step lighter, pressed one step darker, disabled 35 %.
        let lighten = configuration.isPressed ? 0.0 : (hovering && isEnabled ? 0.06 : 0.0)
        let darken = configuration.isPressed ? 0.18 : 0.0
        configuration.label
            .font(TextStyle.label)
            .foregroundColor(foreground)
            .padding(.horizontal, Space.m)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Radius.s).fill(tint))
            .overlay(RoundedRectangle(cornerRadius: Radius.s).fill(Color.white.opacity(lighten)))
            .overlay(RoundedRectangle(cornerRadius: Radius.s).fill(Color.black.opacity(darken)))
            .overlay(RoundedRectangle(cornerRadius: Radius.s).stroke(border, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.35)
            .onHover { hovering = $0 }
    }
}

/// Two to four options side by side; the active one is highlighted.
struct SegmentPicker<Value: Hashable>: View {
    var options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<options.count, id: \.self) { i in
                segment(options[i].value, options[i].title)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
    }

    private func segment(_ value: Value, _ title: String) -> some View {
        let active = value == selection
        return Button(action: { selection = value }) {
            Text(title)
                .font(TextStyle.label)
                .lineLimit(1)
                .foregroundColor(active ? Theme.accent : Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: Radius.s - 1).fill(active ? Theme.raisedHigh : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// On/off setting: a pill with two dots, the active one filled.
struct TwoDotToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(action: { configuration.isOn.toggle() }) {
            HStack {
                configuration.label
                    .font(TextStyle.body)
                    .foregroundColor(Theme.textPrimary)
                Spacer(minLength: Space.s)
                HStack(spacing: 6) {
                    Circle()
                        .fill(configuration.isOn ? Color.clear : Theme.textSecondary)
                        .overlay(Circle().stroke(Theme.textSecondary, lineWidth: 1))
                        .frame(width: 9, height: 9)
                    Circle()
                        .fill(configuration.isOn ? Theme.accent : Color.clear)
                        .overlay(Circle().stroke(configuration.isOn ? Theme.accent : Theme.textSecondary, lineWidth: 1))
                        .frame(width: 9, height: 9)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.raised))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
