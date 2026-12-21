import SwiftUI
import PencilKit

/// Magnified writing dock at the bottom of the screen. It's a second canvas bound to the same page
/// drawing, zoomed into the target region — ink appears on the page as you write, and anything
/// already on the page shows up here.
struct ZoomWritingWindowView: View {
    @ObservedObject var state: ZoomWindowState
    let templateType: PaperTemplateType
    let paperColor: PaperColor
    /// PDF page shown behind the ink, if this is a PDF page.
    let pdfURL: URL?
    let pdfPageIndex: Int?
    @Binding var drawing: PKDrawing
    let isPencilOnly: Bool
    let snapsToShapes: Bool
    let isDark: Bool
    let controller: CanvasController
    let onDrawingChanged: (PKDrawing) -> Void
    /// Called when Right / Next Line runs out of room on this page.
    let onReachPageEnd: () -> Void

    @State private var knownStrokeCount: Int = 0
    @State private var autoAdvanceWork: DispatchWorkItem?

    /// Writing past this fraction of the dock's width moves the region right after a short pause.
    private let autoAdvanceRatio: CGFloat = 0.82

    private var isPdfPage: Bool { pdfURL != nil && pdfPageIndex != nil }
    private var inkIsDark: Bool { !isPdfPage && paperColor.isDark }

    var body: some View {
        VStack(spacing: 0) {
            header

            GeometryReader { geo in
                let m = state.magnification
                ZStack(alignment: .topLeading) {
                    // 1. The page's own background, magnified to the same region
                    if let url = pdfURL, let index = pdfPageIndex {
                        PDFPageBackgroundView(pdfURL: url, pageIndex: index)
                            .frame(width: state.pageSize.width * m, height: state.pageSize.height * m)
                            .offset(x: -state.origin.x * m, y: -state.origin.y * m)
                    } else {
                        PaperBackgroundView(
                            templateType: templateType,
                            paperColor: paperColor,
                            contentScale: m,
                            pageSize: state.pageSize,
                            visibleOrigin: state.origin
                        )
                    }

                    // 2. Auto-advance guide
                    AutoAdvanceZoneOverlay(
                        width: geo.size.width,
                        height: geo.size.height,
                        marginRatio: autoAdvanceRatio,
                        isTriggered: state.autoAdvanceTriggered,
                        isDark: isDark
                    )

                    // 3. The page drawing itself, zoomed into the region
                    PencilCanvasContainer(
                        drawing: $drawing,
                        isPencilOnly: isPencilOnly,
                        controller: controller,
                        onDrawingChanged: { updated in
                            onDrawingChanged(updated)
                            scheduleAutoAdvanceIfNeeded(updated)
                        },
                        contentScale: m,
                        contentOffset: CGPoint(x: state.origin.x * m, y: state.origin.y * m),
                        contentSize: CGSize(width: state.pageSize.width * m, height: state.pageSize.height * m),
                        interfaceStyle: inkIsDark ? .dark : .light,
                        onBeginDrawing: {
                            // Still writing: hold off on moving the region.
                            autoAdvanceWork?.cancel()
                        },
                        snapsToShapes: snapsToShapes
                    )
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipped()
                .onAppear { state.dockSize = geo.size }
                .onChange(of: geo.size) { state.dockSize = geo.size }
            }
            .frame(height: 250)
        }
        .background(FolioTheme.surface(isDark: isDark))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.18), radius: 16, x: 0, y: -4)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(FolioTheme.accent(isDark: isDark).opacity(0.4), lineWidth: 1)
        )
        .onAppear { knownStrokeCount = drawing.strokes.count }
    }

    private var header: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "plus.magnifyingglass")
                    .foregroundColor(FolioTheme.accent(isDark: isDark))
                    .font(.system(size: 16, weight: .semibold))
                Text("Zoom Window")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(FolioTheme.text(isDark: isDark))
            }

            // Magnification is set by resizing the box on the page; this just reports it.
            Text(String(format: "%.1f×", state.magnification))
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(FolioTheme.divider(isDark: isDark).opacity(0.5))
                .cornerRadius(6)
                .accessibilityLabel(String(format: "Magnification %.1f times. Drag the corner of the box on the page to change it.", state.magnification))

            Spacer()

            HStack(spacing: 12) {
                roundButton("chevron.left", label: "Move left") {
                    state.advanceLeft(lineHeight: templateType.lineHeight)
                }
                roundButton("chevron.right", label: "Move right") {
                    moveRight()
                }

                Button {
                    autoAdvanceWork?.cancel()
                    withAnimation(.spring(response: 0.3)) {
                        if !state.nextLine(lineHeight: templateType.lineHeight) {
                            onReachPageEnd()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "return")
                            .font(.system(size: 14, weight: .bold))
                        Text("Next Line")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(FolioTheme.accent(isDark: isDark))
                    .foregroundColor(.white)
                    .cornerRadius(16)
                }
                .buttonStyle(PlainButtonStyle())

                Divider().frame(height: 20)

                roundButton("xmark", label: "Close zoom window") {
                    state.isVisible = false
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(Rectangle().fill(FolioTheme.divider(isDark: isDark)).frame(height: 1), alignment: .bottom)
    }

    private func roundButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { action() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(FolioTheme.text(isDark: isDark))
                .frame(width: 32, height: 32)
                .background(FolioTheme.divider(isDark: isDark).opacity(0.5))
                .clipShape(Circle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
    }

    private func moveRight() {
        autoAdvanceWork?.cancel()
        if !state.advanceRight(lineHeight: templateType.lineHeight) {
            onReachPageEnd()
        }
    }

    /// When a new stroke reaches the right-hand zone, slide the region along after a short pause.
    private func scheduleAutoAdvanceIfNeeded(_ updated: PKDrawing) {
        defer { knownStrokeCount = updated.strokes.count }
        guard updated.strokes.count > knownStrokeCount, let last = updated.strokes.last else { return }
        let triggerX = state.origin.x + state.regionSize.width * autoAdvanceRatio
        guard last.renderBounds.maxX >= triggerX else { return }

        state.autoAdvanceTriggered = true
        autoAdvanceWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                moveRight()
            }
        }
        autoAdvanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }
}

/// Visual guide showing where writing triggers the region to move right.
struct AutoAdvanceZoneOverlay: View {
    let width: CGFloat
    let height: CGFloat
    let marginRatio: CGFloat
    let isTriggered: Bool
    let isDark: Bool

    var body: some View {
        let marginX = width * marginRatio
        let accent = FolioTheme.accent(isDark: isDark)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(accent.opacity(isTriggered ? 0.12 : 0.04))
                .frame(width: width - marginX, height: height)
                .offset(x: marginX)

            Path { path in
                path.move(to: CGPoint(x: marginX, y: 0))
                path.addLine(to: CGPoint(x: marginX, y: height))
            }
            .stroke(accent.opacity(isTriggered ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}
