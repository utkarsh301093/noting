import SwiftUI

/// Types of paper templates for notebook pages.
enum PaperTemplateType: String, Codable, CaseIterable, Identifiable {
    case blank = "Blank"
    case ruled = "Ruled / Lined"
    case ruledNarrow = "Ruled Narrow"
    case grid = "Grid / Graph"
    case dotGrid = "Dot Grid"
    case cornell = "Cornell Notes"
    case financialLedger = "Financial Ledger"
    case slideNotes = "Slide Presentation Notes"

    var id: String { rawValue }
    var displayName: String { rawValue }

    var iconName: String {
        switch self {
        case .blank: return "doc"
        case .ruled: return "line.horizontal.3"
        case .ruledNarrow: return "text.alignleft"
        case .grid: return "squareshape.split.3x3"
        case .dotGrid: return "circle.grid.3x3.fill"
        case .cornell: return "rectangle.split.3x1"
        case .financialLedger: return "tablecells"
        case .slideNotes: return "rectangle.inset.topthird.fill"
        }
    }

    var description: String {
        switch self {
        case .blank:
            return "Clean sheet without rules. Great for sketching and freeform thinking."
        case .ruled:
            return "Standard ruled lines (28pt) with left margin."
        case .ruledNarrow:
            return "Compact ruled lines (20pt) for dense writing."
        case .grid:
            return "5mm square grid for graphs, diagrams and math."
        case .dotGrid:
            return "Subtle 5mm dot grid for structured layouts, matrices, and tables."
        case .cornell:
            return "Classic Cornell format: Cue column, Notes section, and Bottom Summary."
        case .financialLedger:
            return "3-column accounting ledger for budgets, accounts and tables of figures."
        case .slideNotes:
            return "Upper slide frame with ruled note-taking lines below."
        }
    }

    /// Default line height for text alignment and Zoom Window auto-advance
    var lineHeight: CGFloat {
        switch self {
        case .blank: return 32.0
        case .ruled: return 28.0
        case .ruledNarrow: return 20.0
        case .grid: return 24.0
        case .dotGrid: return 24.0
        case .cornell: return 28.0
        case .financialLedger: return 26.0
        case .slideNotes: return 24.0
        }
    }
}

/// Paper background tone.
enum PaperColor: String, Codable, CaseIterable, Identifiable {
    case ivory = "Ivory Cream"
    case white = "Pure White"
    case sepia = "Warm Sepia"
    case dark = "Dark Charcoal"

    var id: String { rawValue }

    var backgroundColor: Color {
        switch self {
        case .ivory: return BrandTheme.paperIvory
        case .white: return Color.white
        case .sepia: return BrandTheme.paperSepia
        case .dark: return BrandTheme.paperDark
        }
    }

    var rulingColor: Color {
        switch self {
        case .ivory: return Color(hex: "#DBD7CA")
        case .white: return Color(hex: "#EEF0F4")
        case .sepia: return Color(hex: "#E2D6BE")
        case .dark: return Color(hex: "#2E2E32")
        }
    }

    var isDark: Bool {
        self == .dark
    }
}
