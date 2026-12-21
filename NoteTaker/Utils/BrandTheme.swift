import SwiftUI

/// Paper, folder and cover colors.
enum BrandTheme {
    /// Color of new folders and notebooks: the app's gold accent.
    static let defaultColorHex = "#b68235"

    static let purple = Color(hex: "#4E2A84")
    static let teal = Color(hex: "#007E8A")
    static let slate = Color(hex: "#546E7A")
    static let bookmark = Color(hex: "#D4AF37")

    // MARK: - Paper

    static let paperIvory = Color(hex: "#FCFAF2")
    static let paperSepia = Color(hex: "#F5EFDC")
    static let paperDark = Color(hex: "#1A1A1C")
    static let paperMarginRed = Color(hex: "#EE7777")

    /// Choices for folder and notebook covers. The hex values are saved in the library.
    static let coverColors: [(name: String, hex: String)] = [
        ("Gold", defaultColorHex),
        ("Purple", "#4E2A84"),
        ("Blue", "#235C97"),
        ("Teal", "#007E8A"),
        ("Green", "#2E7D32"),
        ("Coral", "#E05A47"),
        ("Slate", "#546E7A")
    ]
}

extension Color {
    /// Parses `#RGB`, `#RRGGBB` or `#AARRGGBB`; anything else becomes black.
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
