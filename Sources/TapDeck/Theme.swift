import SwiftUI

/// Design tokens. Every view takes its colors, spacing, radii and type from here.
enum Theme {
    // Surfaces
    static let background = Color(hex: 0x0E0F12)
    static let surface = Color(hex: 0x16181D)
    static let raised = Color(hex: 0x1F2229)
    static let stroke = Color.white.opacity(0.08)

    // Text
    static let textPrimary = Color(hex: 0xF2F3F5)
    static let textSecondary = Color(hex: 0x9BA1AD)
    static let textTertiary = Color(hex: 0x636975)

    // Signals
    static let accent = Color(hex: 0xFF6A3D)
    static let record = Color(hex: 0xFF453A)
    static let ok = Color(hex: 0x34C77B)
    static let warning = Color(hex: 0xF5B83D)

    /// Pad colors, chosen to stay distinguishable on the dark surface.
    static let padColors: [Color] = [
        Color(hex: 0xFF6A3D), Color(hex: 0xF5B83D), Color(hex: 0xB5D94C), Color(hex: 0x34C77B),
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

/// Shared button look: filled for the main action of an area, quiet for everything else.
struct DeckButtonStyle: ButtonStyle {
    var tint: Color = Theme.raised
    var foreground: Color = Theme.textPrimary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TextStyle.label)
            .foregroundColor(foreground)
            .padding(.horizontal, Space.m)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Radius.s).fill(tint))
            .overlay(RoundedRectangle(cornerRadius: Radius.s).stroke(Theme.stroke, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
