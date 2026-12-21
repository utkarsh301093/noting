import SwiftUI
import PencilKit

/// One page in the editor: paper or PDF background, its ink, and the optional PDF side margin.
struct FolioPageCanvasCard: View {
    let page: NotePage
    let doc: NoteDocument
    /// On-screen points per logical page point.
    let scale: CGFloat
    let isDark: Bool
    let showMargin: Bool
    let allowsFingerDrawing: Bool
    let showsToolPicker: Bool
    let snapsToShapes: Bool
    let isZoomTarget: Bool
    @ObservedObject var store: DocumentStore
    let canvasController: CanvasController
    @ObservedObject var zoomState: ZoomWindowState
    let onActivate: () -> Void
    let onDrawingSaved: (PKDrawing) -> Void

    @State private var pageDrawing: PKDrawing = PKDrawing()
    @State private var marginDrawing: PKDrawing = PKDrawing()
    @State private var hasLoaded: Bool = false

    private var pdfURL: URL? {
        doc.pdfFileName.map { store.pdfURL(for: $0) }
    }

    private var isPdfPage: Bool {
        page.pdfPageIndex != nil && pdfURL != nil
    }

    private var logicalSize: CGSize {
        guard isPdfPage, let url = pdfURL, let idx = page.pdfPageIndex else {
            return PageGeometry.notebookSize
        }
        let pdf = PDFPageBackgroundView.cachedDocument(for: url)
        return PageGeometry.logicalSize(for: pdf?.page(at: idx))
    }

    /// Paper shown behind notebook pages; dark mode uses charcoal paper.
    private var displayedPaper: PaperColor {
        isDark ? .dark : page.paperColor
    }

    /// PDF pages are always light, so their ink must render in light mode.
    private var pageIsDark: Bool {
        !isPdfPage && displayedPaper.isDark
    }

    var body: some View {
        let size = logicalSize
        let displaySize = CGSize(width: size.width * scale, height: size.height * scale)

        HStack(alignment: .top, spacing: 8) {
            // Main Page (Paper or PDF)
            ZStack(alignment: .topLeading) {
                // 1. Background
                if isPdfPage, let url = pdfURL, let pdfIdx = page.pdfPageIndex {
                    PDFPageBackgroundView(pdfURL: url, pageIndex: pdfIdx)
                } else {
                    PaperBackgroundView(
                        templateType: page.templateType,
                        paperColor: displayedPaper,
                        contentScale: scale
                    )
                }

                // 2. PencilKit drawing layer (logical coordinates, scaled to fit)
                PencilCanvasContainer(
                    drawing: $pageDrawing,
                    isPencilOnly: !allowsFingerDrawing,
                    controller: canvasController,
                    onDrawingChanged: { updated in
                        store.saveDrawing(updated, for: page)
                        onDrawingSaved(updated)
                    },
                    contentScale: scale,
                    interfaceStyle: pageIsDark ? .dark : .light,
                    showsToolPicker: showsToolPicker,
                    onBeginDrawing: onActivate,
                    snapsToShapes: snapsToShapes
                )

                // 3. Zoom Window target box, only on the page being written on
                if zoomState.isVisible && isZoomTarget {
                    TargetBoxOverlay(state: zoomState, isDark: isDark)
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: displaySize.width, height: displaySize.height, alignment: .topLeading)
                }

                // 4. Page number stamp
                HStack(spacing: 4) {
                    Spacer()
                    if page.isBookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 11))
                            .foregroundColor(FolioTheme.accent(isDark: isDark))
                    }
                    Text("\(page.pageIndex + 1)")
                        .font(.system(size: 11, weight: .medium, design: .serif))
                        .foregroundColor(FolioTheme.textSecondary(isDark: pageIsDark).opacity(0.6))
                }
                .padding(.top, 10)
                .padding(.trailing, 14)
                .allowsHitTesting(false)
            }
            .frame(width: displaySize.width, height: displaySize.height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: Color.black.opacity(isDark ? 0.4 : 0.12), radius: 8, x: 0, y: 3)

            // Writable side margin for PDFs
            if showMargin && doc.type == .pdfDocument {
                let marginWidth = PageGeometry.marginLogicalWidth * scale
                ZStack(alignment: .topLeading) {
                    PaperBackgroundView(
                        templateType: .dotGrid,
                        paperColor: isDark ? .dark : .ivory,
                        contentScale: scale
                    )

                    Text("MARGIN NOTES")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.0)
                        .foregroundColor(FolioTheme.accent(isDark: isDark).opacity(0.7))
                        .padding(10)
                        .allowsHitTesting(false)

                    PencilCanvasContainer(
                        drawing: $marginDrawing,
                        isPencilOnly: !allowsFingerDrawing,
                        controller: canvasController,
                        onDrawingChanged: { updated in
                            store.saveMarginDrawing(updated, for: page)
                        },
                        contentScale: scale,
                        interfaceStyle: isDark ? .dark : .light,
                        showsToolPicker: showsToolPicker,
                        onBeginDrawing: onActivate,
                        snapsToShapes: snapsToShapes
                    )
                }
                .frame(width: marginWidth, height: displaySize.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(FolioTheme.accent(isDark: isDark).opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .allowsHitTesting(false)
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if !hasLoaded {
                pageDrawing = store.loadDrawing(for: page)
                marginDrawing = store.loadMarginDrawing(for: page)
                hasLoaded = true
            }
        }
        .onChange(of: store.drawingRevision(for: page.id)) {
            // Written elsewhere (e.g. Zoom Window or another device) — pick up the new strokes.
            pageDrawing = store.loadDrawing(for: page)
            marginDrawing = store.loadMarginDrawing(for: page)
        }
    }
}
