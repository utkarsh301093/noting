import UIKit
import PencilKit
import PDFKit
import os

/// Exports notebooks and annotated PDFs as flattened PDF files.
@MainActor
final class PDFExportService {
    static let shared = PDFExportService()

    private let log = Logger(subsystem: "OkNoted", category: "Export")

    private init() {}

    /// Exports the full document into a flattened PDF file stored at a temporary URL.
    ///
    /// Drawings are stored in `PageGeometry`'s logical space and scaled onto each output page.
    /// PDF pages keep their original size; if a page has margin notes, the page is widened to include them.
    func exportDocumentToPDF(
        document: NoteDocument,
        store: DocumentStore
    ) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
        let safeTitle = document.title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let exportURL = tempDir.appendingPathComponent("\(safeTitle.isEmpty ? "Notes" : safeTitle).pdf")
        try? FileManager.default.removeItem(at: exportURL)

        let defaultBounds = CGRect(origin: .zero, size: PageGeometry.notebookSize)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: defaultBounds)

        var originalPDFDoc: PDFDocument? = nil
        if let pdfFileName = document.pdfFileName {
            originalPDFDoc = PDFDocument(url: store.pdfURL(for: pdfFileName))
        }

        // Exports always use light-mode paper and ink, regardless of the current app theme.
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)

        do {
            try pdfRenderer.writePDF(to: exportURL) { context in
                for page in document.pages {
                    let pdfPage = page.pdfPageIndex.flatMap { originalPDFDoc?.page(at: $0) }
                    let logicalSize = pdfPage != nil ? PageGeometry.logicalSize(for: pdfPage) : PageGeometry.notebookSize
                    let pageSize = pdfPage.map { PageGeometry.displayBounds(of: $0) } ?? PageGeometry.notebookSize
                    let scale = pageSize.width / logicalSize.width

                    let marginDrawing = pdfPage != nil ? store.loadMarginDrawing(for: page) : PKDrawing()
                    let hasMargin = !marginDrawing.strokes.isEmpty
                    let marginWidth = hasMargin ? PageGeometry.marginLogicalWidth * scale : 0

                    let pageRect = CGRect(origin: .zero, size: pageSize)
                    context.beginPage(withBounds: CGRect(x: 0, y: 0, width: pageSize.width + marginWidth, height: pageSize.height), pageInfo: [:])
                    let cgContext = context.cgContext

                    // 1. Background (original PDF page or paper template)
                    if let pdfPage = pdfPage {
                        cgContext.setFillColor(UIColor.white.cgColor)
                        cgContext.fill(pageRect)
                        // PDFKit draws in PDF (bottom-left origin) coordinates
                        cgContext.saveGState()
                        cgContext.translateBy(x: 0, y: pageSize.height)
                        cgContext.scaleBy(x: 1.0, y: -1.0)
                        pdfPage.draw(with: .cropBox, to: cgContext)
                        cgContext.restoreGState()
                    } else {
                        cgContext.saveGState()
                        cgContext.scaleBy(x: scale, y: scale)
                        drawPaper(page.templateType, color: page.paperColor, size: logicalSize, in: cgContext)
                        cgContext.restoreGState()
                    }

                    // 2. Handwriting
                    let drawing = store.loadDrawing(for: page)
                    if !drawing.strokes.isEmpty {
                        lightTraits.performAsCurrent {
                            let image = drawing.image(from: CGRect(origin: .zero, size: logicalSize), scale: max(2.0, scale * 2.0))
                            image.draw(in: pageRect)
                        }
                    }

                    // 3. Margin notes beside PDF pages
                    if hasMargin {
                        let marginLogical = CGSize(width: PageGeometry.marginLogicalWidth, height: logicalSize.height)
                        let marginRect = CGRect(x: pageSize.width, y: 0, width: marginWidth, height: pageSize.height)
                        cgContext.saveGState()
                        cgContext.translateBy(x: pageSize.width, y: 0)
                        cgContext.scaleBy(x: scale, y: scale)
                        drawPaper(.dotGrid, color: .ivory, size: marginLogical, in: cgContext)
                        cgContext.restoreGState()

                        cgContext.setStrokeColor(UIColor(FolioTheme.LightPalette.accent).cgColor)
                        cgContext.setLineWidth(1)
                        cgContext.move(to: CGPoint(x: pageSize.width, y: 0))
                        cgContext.addLine(to: CGPoint(x: pageSize.width, y: pageSize.height))
                        cgContext.strokePath()

                        lightTraits.performAsCurrent {
                            let image = marginDrawing.image(from: CGRect(origin: .zero, size: marginLogical), scale: max(2.0, scale * 2.0))
                            image.draw(in: marginRect)
                        }
                    }
                }
            }
            return exportURL
        } catch {
            log.error("Failed to export PDF: \(error)")
            return nil
        }
    }

    private func drawPaper(_ template: PaperTemplateType, color: PaperColor, size: CGSize, in context: CGContext) {
        context.setFillColor(UIColor(color.backgroundColor).cgColor)
        context.fill(CGRect(origin: .zero, size: size))

        for layer in PaperRuling(template: template, paperColor: color, size: size).layers {
            let layerColor = UIColor(layer.color).cgColor
            context.addPath(layer.path.cgPath)
            switch layer.style {
            case .fill:
                context.setFillColor(layerColor)
                context.fillPath()
            case .stroke(let width):
                context.setStrokeColor(layerColor)
                context.setLineWidth(width)
                context.strokePath()
            }
        }
    }
}
