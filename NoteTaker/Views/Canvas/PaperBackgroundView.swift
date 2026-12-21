import SwiftUI

/// Draws the paper behind a notebook page.
struct PaperBackgroundView: View {
    let templateType: PaperTemplateType
    let paperColor: PaperColor
    /// On-screen points per logical point; matches the drawing canvas above it so rulings line up with ink.
    let contentScale: CGFloat
    /// Full logical page size, when only part of the page is shown (Zoom Window). Nil = the view is the whole page.
    let pageSize: CGSize?
    /// Logical point shown at the view's top-left corner.
    let visibleOrigin: CGPoint

    init(
        templateType: PaperTemplateType,
        paperColor: PaperColor,
        contentScale: CGFloat = 1.0,
        pageSize: CGSize? = nil,
        visibleOrigin: CGPoint = .zero
    ) {
        self.templateType = templateType
        self.paperColor = paperColor
        self.contentScale = max(contentScale, 0.05)
        self.pageSize = pageSize
        self.visibleOrigin = visibleOrigin
    }

    var body: some View {
        Canvas { context, displaySize in
            context.scaleBy(x: contentScale, y: contentScale)
            context.translateBy(x: -visibleOrigin.x, y: -visibleOrigin.y)
            let size = pageSize ?? CGSize(width: displaySize.width / contentScale, height: displaySize.height / contentScale)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paperColor.backgroundColor))

            for layer in PaperRuling(template: templateType, paperColor: paperColor, size: size).layers {
                switch layer.style {
                case .fill:
                    context.fill(layer.path, with: .color(layer.color))
                case .stroke(let width):
                    context.stroke(layer.path, with: .color(layer.color), lineWidth: width)
                }
            }
        }
    }
}
