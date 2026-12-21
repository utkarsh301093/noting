import SwiftUI

/// The lines, dots and frames printed on a paper template, in logical page coordinates.
/// The on-screen page and the PDF export both draw these layers, so they always match.
struct PaperRuling {
    enum Style: Equatable {
        case fill
        case stroke(width: CGFloat)
    }

    struct Layer {
        let path: Path
        let color: Color
        let style: Style
    }

    /// Layers in drawing order, on top of the paper color.
    let layers: [Layer]

    /// Where the vertical margin line sits on ruled paper.
    static let marginX: CGFloat = 80
    private static let gridStep: CGFloat = 24
    private static let bottomInset: CGFloat = 40

    init(template: PaperTemplateType, paperColor: PaperColor, size: CGSize) {
        let ruling = paperColor.rulingColor
        let lineHeight = template.lineHeight

        switch template {
        case .blank:
            layers = []

        case .ruled, .ruledNarrow:
            layers = [
                Self.lines(from: lineHeight * 2, to: size.height - Self.bottomInset, spacing: lineHeight, x: 0...size.width, color: ruling),
                Layer(path: Self.path([(Self.marginX, 0, Self.marginX, size.height)]), color: BrandTheme.paperMarginRed.opacity(0.6), style: .stroke(width: 1.5))
            ]

        case .grid:
            var grid = Path()
            for x in stride(from: Self.gridStep, to: size.width, by: Self.gridStep) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: Self.gridStep, to: size.height, by: Self.gridStep) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            layers = [Layer(path: grid, color: ruling, style: .stroke(width: 0.8))]

        case .dotGrid:
            let radius: CGFloat = 1.2
            var dots = Path()
            for y in stride(from: Self.gridStep, to: size.height, by: Self.gridStep) {
                for x in stride(from: Self.gridStep, to: size.width, by: Self.gridStep) {
                    dots.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                }
            }
            layers = [Layer(path: dots, color: ruling, style: .fill)]

        case .cornell:
            let cueWidth: CGFloat = 180
            let headerY: CGFloat = 70
            let summaryY = size.height - 160
            layers = [
                Self.lines(from: headerY + lineHeight, to: summaryY, spacing: lineHeight, x: cueWidth...size.width, color: ruling),
                Layer(
                    path: Self.path([
                        (0, headerY, size.width, headerY),
                        (cueWidth, headerY, cueWidth, summaryY),
                        (0, summaryY, size.width, summaryY)
                    ]),
                    color: BrandTheme.purple.opacity(0.7),
                    style: .stroke(width: 2)
                )
            ]

        case .financialLedger:
            let columns = [size.width * 0.45, size.width * 0.72]
            layers = [
                Self.lines(from: lineHeight * 2, to: size.height - Self.bottomInset, spacing: lineHeight, x: 0...size.width, color: ruling),
                Layer(path: Self.path(columns.map { ($0, 0, $0, size.height) }), color: BrandTheme.teal.opacity(0.6), style: .stroke(width: 1.5))
            ]

        case .slideNotes:
            let inset: CGFloat = 40
            let slide = CGRect(x: inset, y: 50, width: size.width - inset * 2, height: size.height * 0.42)
            layers = [
                Layer(path: Path(roundedRect: slide, cornerRadius: 8), color: BrandTheme.slate.opacity(0.4), style: .stroke(width: 1.5)),
                Self.lines(from: slide.maxY + lineHeight * 1.5, to: size.height - Self.bottomInset, spacing: lineHeight, x: inset...(size.width - inset), color: ruling)
            ]
        }
    }

    /// Evenly spaced horizontal writing lines.
    private static func lines(from top: CGFloat, to bottom: CGFloat, spacing: CGFloat, x: ClosedRange<CGFloat>, color: Color) -> Layer {
        let segments = stride(from: top, to: bottom, by: spacing).map { (x.lowerBound, $0, x.upperBound, $0) }
        return Layer(path: path(segments), color: color, style: .stroke(width: 1))
    }

    private static func path(_ segments: [(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)]) -> Path {
        var path = Path()
        for segment in segments {
            path.move(to: CGPoint(x: segment.x1, y: segment.y1))
            path.addLine(to: CGPoint(x: segment.x2, y: segment.y2))
        }
        return path
    }
}
