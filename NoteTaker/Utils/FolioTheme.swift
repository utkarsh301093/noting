import SwiftUI

/// The app's look: serif headings, hairline dividers, warm neutral backgrounds and a gold accent.
enum FolioTheme {

    // MARK: - Core Theme Palettes (Light & Dark)

    enum LightPalette {
        static let bg = Color(hex: "#f3f2f2")
        static let surface = Color(hex: "#eae9e9")
        static let text = Color(hex: "#201f1d")
        static let textSecondary = Color(hex: "#605d5d")
        static let accent = Color(hex: "#b68235")
        static let divider = Color(hex: "#201f1d").opacity(0.16)
    }

    enum DarkPalette {
        static let bg = Color(hex: "#181717")
        static let surface = Color(hex: "#222121")
        static let card = Color(hex: "#282727")
        static let text = Color(hex: "#f3f2f2")
        static let textSecondary = Color(hex: "#a6a2a2")
        static let accent = Color(hex: "#e1ad66")
        static let divider = Color.white.opacity(0.14)
    }

    // MARK: - Dynamic Color Resolver

    static func bg(isDark: Bool) -> Color {
        isDark ? DarkPalette.bg : LightPalette.bg
    }

    static func surface(isDark: Bool) -> Color {
        isDark ? DarkPalette.surface : LightPalette.surface
    }

    static func text(isDark: Bool) -> Color {
        isDark ? DarkPalette.text : LightPalette.text
    }

    static func textSecondary(isDark: Bool) -> Color {
        isDark ? DarkPalette.textSecondary : LightPalette.textSecondary
    }

    static func accent(isDark: Bool) -> Color {
        isDark ? DarkPalette.accent : LightPalette.accent
    }

    static func divider(isDark: Bool) -> Color {
        isDark ? DarkPalette.divider : LightPalette.divider
    }

    /// Background of cards, chips and fields that sit on top of `bg` or `surface`.
    static func card(isDark: Bool) -> Color {
        isDark ? DarkPalette.card : .white
    }

    /// Text and icons of actions that delete something.
    static let destructive = Color(hex: "#B54D35")

    // MARK: - Typography

    /// Serif font for headings.
    static func serifHeading(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}
