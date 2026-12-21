import SwiftUI
import PencilKit
import PDFKit

/// The editor: a continuous vertical stack of pages with floating controls.
/// - Pages render full-width, stacked vertically; drawings live in a fixed logical page space
///   (see `PageGeometry`) so ink stays aligned across rotation and margin toggling.
/// - Top-Left: "‹ Library" button (also Esc on a keyboard) and the Files chip (Document Properties & File Manager).
/// - Top-Center: Toolbar capsule (zoom window, snap-to-shape, paper, bookmark, undo/redo, margin, input, theme, focus).
/// - Top-Right: Pages chip (current page / total, opens the thumbnail grid).
/// - PDFs get an optional writable side margin that can be hidden for full-width reading.
/// - Focus mode hides all chrome; a single small button brings it back.
struct FolioImmersiveEditorView: View {
    let documentId: UUID
    @ObservedObject var store = DocumentStore.shared
    @ObservedObject var theme = ThemeManager.shared
    var onBackToLibrary: () -> Void
    var onOpenDocument: (UUID) -> Void

    // Canvas & Hardware controller
    @StateObject private var canvasController = CanvasController()

    // Floating UI visibility
    @State private var isChromeVisible: Bool = true
    @State private var showDocumentProperties: Bool = false
    @State private var showQuickSwitcher: Bool = false
    @State private var showThumbnails: Bool = false
    @State private var showTemplatePicker: Bool = false
    @AppStorage("folio.toolPickerVisible") private var isToolPickerVisible: Bool = true
    @AppStorage("folio.allowFingerDrawing") private var allowsFingerDrawing: Bool = false
    @AppStorage("folio.snapToShapes") private var snapsToShapes: Bool = true
    @State private var showSnapHint: Bool = false

    // PDF Export
    @State private var exportedPDFURL: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var isExporting: Bool = false

    // Page tracking
    @State private var scrolledPageId: UUID? = nil
    @State private var activePageId: UUID? = nil

    // Zoom window
    @StateObject private var zoomState = ZoomWindowState()
    @State private var activeZoomDrawing: PKDrawing = PKDrawing()
    /// Where pages currently sit in the scroll viewport; read when placing the zoom region.
    @State private var pageFrames = PageFrameTracker()

    private var isDark: Bool { theme.isDarkMode }

    private var document: NoteDocument? {
        store.documents.first { $0.id == documentId }
    }

    /// The page tools act on: the one last written on, else the one scrolled into view.
    private var activePage: NotePage? {
        guard let doc = document else { return nil }
        return doc.pages.first { $0.id == activePageId } ?? doc.pages.first
    }

    private var activePageNumber: Int {
        guard let doc = document, let page = activePage,
              let idx = doc.pages.firstIndex(where: { $0.id == page.id }) else { return 1 }
        return idx + 1
    }

    init(
        documentId: UUID,
        onBackToLibrary: @escaping () -> Void,
        onOpenDocument: @escaping (UUID) -> Void = { _ in }
    ) {
        self.documentId = documentId
        self.onBackToLibrary = onBackToLibrary
        self.onOpenDocument = onOpenDocument
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let doc = document {
                pageStack(doc: doc)

                if isChromeVisible {
                    topChrome(doc: doc)
                        .transition(.opacity)
                } else {
                    exitFocusButton
                        .transition(.opacity)
                }

                if showSnapHint {
                    Text("Snap to shape is on — draw a line or shape and hold the pencil still for 2 seconds.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.8))
                        .cornerRadius(20)
                        .padding(.top, 80)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                // Quick switcher
                if showQuickSwitcher {
                    HStack(spacing: 0) {
                        FolioQuickSwitcherPanel(
                            currentDoc: doc,
                            store: store,
                            isDark: isDark,
                            onClose: {
                                withAnimation(.spring(response: 0.3)) {
                                    showQuickSwitcher = false
                                }
                            },
                            onSelectDoc: { newDoc in
                                switchDocument(to: newDoc)
                            },
                            onBackToLibrary: onBackToLibrary
                        )
                        Spacer()
                    }
                    .padding(.leading, 20)
                    .padding(.top, 78)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                // Zoom window
                if zoomState.isVisible, let targetPage = activePage {
                    VStack {
                        Spacer()
                        ZoomWritingWindowView(
                            state: zoomState,
                            templateType: targetPage.pdfPageIndex == nil ? targetPage.templateType : .blank,
                            paperColor: displayedPaper(for: targetPage),
                            pdfURL: targetPage.pdfPageIndex == nil ? nil : doc.pdfFileName.map { store.pdfURL(for: $0) },
                            pdfPageIndex: targetPage.pdfPageIndex,
                            drawing: $activeZoomDrawing,
                            isPencilOnly: !allowsFingerDrawing,
                            snapsToShapes: snapsToShapes,
                            isDark: isDark,
                            controller: canvasController,
                            onDrawingChanged: { updated in
                                // Same drawing as the page: save it and let the page canvas pick it up live.
                                store.saveDrawing(updated, for: targetPage, notifyCanvases: true)
                            },
                            onReachPageEnd: continueZoomOnNextPage
                        )
                        .id(targetPage.id)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            } else {
                // Document was deleted or is missing
                VStack(spacing: 12) {
                    Text("This document is no longer available.")
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                    Button("Back to Library", action: onBackToLibrary)
                        .foregroundColor(FolioTheme.accent(isDark: isDark))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(FolioTheme.surface(isDark: isDark))
            }
        }
        .onAppear {
            if activePageId == nil {
                activePageId = document?.pages.first?.id
            }
        }
        .onChange(of: scrolledPageId) {
            // While zooming, the zoom region decides the page; scrolling to follow it mustn't move it.
            if !zoomState.isVisible, let id = scrolledPageId {
                activePageId = id
            }
        }
        .onChange(of: activePageId) {
            refreshZoomTarget()
        }
        .onChange(of: zoomState.isVisible) {
            if zoomState.isVisible {
                placeZoomInViewport()
            }
        }
        .sheet(isPresented: $showDocumentProperties) {
            if let doc = document {
                FolioDocumentPropertiesSheet(
                    documentId: doc.id,
                    store: store,
                    isDark: isDark,
                    onClose: {
                        showDocumentProperties = false
                    },
                    onOpenQuickSwitcher: {
                        showDocumentProperties = false
                        withAnimation(.spring(response: 0.35)) {
                            showQuickSwitcher = true
                        }
                    },
                    onDocumentDeleted: {
                        onBackToLibrary()
                    },
                    onExportPDF: {
                        exportToPDF()
                    }
                )
            }
        }
        .sheet(isPresented: $showThumbnails) {
            if let doc = document {
                PageThumbnailsSheet(
                    document: doc,
                    store: store,
                    currentPageId: activePage?.id,
                    onSelectPage: { pageId in
                        jumpToPage(pageId)
                    }
                )
            }
        }
        .sheet(isPresented: $showTemplatePicker) {
            if let doc = document, let page = activePage {
                TemplatePickerSheet(
                    selectedTemplate: Binding(
                        get: { page.templateType },
                        set: { store.updatePagePaper(pageId: page.id, in: doc.id, template: $0) }
                    ),
                    selectedPaperColor: Binding(
                        get: { page.paperColor },
                        set: { store.updatePagePaper(pageId: page.id, in: doc.id, color: $0) }
                    ),
                    onApplyToAllPages: {
                        let current = store.documents.first { $0.id == doc.id }?.pages.first { $0.id == page.id } ?? page
                        store.applyPaperToAllPages(in: doc.id, template: current.templateType, color: current.paperColor)
                    }
                )
            }
        }
        .sheet(isPresented: $showShareSheet, onDismiss: {
            // Don't leave exported copies of notes lying around in temporary storage.
            if let url = exportedPDFURL {
                try? FileManager.default.removeItem(at: url)
                exportedPDFURL = nil
            }
        }) {
            if let url = exportedPDFURL {
                ShareSheet(items: [url])
            }
        }
    }

    // MARK: - Page Stack

    @ViewBuilder
    private func pageStack(doc: NoteDocument) -> some View {
        GeometryReader { geo in
            let showMargin = doc.type == .pdfDocument && doc.isMarginVisible
            let horizontalPadding: CGFloat = isChromeVisible ? 16 : 8
            let marginGap: CGFloat = showMargin ? 8 : 0
            let logicalWidth = PageGeometry.logicalWidth + (showMargin ? PageGeometry.marginLogicalWidth : 0)
            let availableWidth = max(320, geo.size.width - horizontalPadding * 2 - marginGap)
            let scale = availableWidth / logicalWidth

            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    LazyVStack(spacing: 24) {
                        ForEach(doc.pages) { page in
                            FolioPageCanvasCard(
                                page: page,
                                doc: doc,
                                scale: scale,
                                isDark: isDark,
                                showMargin: showMargin,
                                allowsFingerDrawing: allowsFingerDrawing,
                                showsToolPicker: isToolPickerVisible,
                                snapsToShapes: snapsToShapes,
                                isZoomTarget: page.id == activePage?.id,
                                store: store,
                                canvasController: canvasController,
                                zoomState: zoomState,
                                onActivate: {
                                    activePageId = page.id
                                },
                                onDrawingSaved: { saved in
                                    if zoomState.isVisible && page.id == activePage?.id {
                                        activeZoomDrawing = saved
                                    }
                                }
                            )
                            .background(
                                GeometryReader { cardGeo in
                                    Color.clear.preference(
                                        key: PageFramesPreferenceKey.self,
                                        value: [page.id: cardGeo.frame(in: .named(Self.scrollSpace))]
                                    )
                                }
                            )
                            .id(page.id)
                        }
                    }
                    .scrollTargetLayout()

                    // Prominent [ + Add Page ] button at the bottom
                    Button {
                        addNewPage(atEnd: true)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(FolioTheme.accent(isDark: isDark))

                            Text("Add Page \(doc.pages.count + 1)")
                                .font(FolioTheme.serifHeading(size: 16, weight: .semibold))
                                .foregroundColor(FolioTheme.text(isDark: isDark))
                        }
                        .padding(.horizontal, 32)
                        .padding(.vertical, 14)
                        .background(FolioTheme.card(isDark: isDark))
                        .cornerRadius(24)
                        .overlay(
                            Capsule()
                                .stroke(FolioTheme.accent(isDark: isDark).opacity(0.4), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(isDark ? 0.35 : 0.08), radius: 8, x: 0, y: 3)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.top, 40)
                    .padding(.bottom, zoomState.isVisible ? 340 : 120)
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.top, isChromeVisible ? 80 : 16)
            }
            .scrollPosition(id: $scrolledPageId, anchor: .top)
            .coordinateSpace(.named(Self.scrollSpace))
            .onPreferenceChange(PageFramesPreferenceKey.self) { frames in
                pageFrames.frames = frames
            }
            .onChange(of: scale, initial: true) { pageFrames.scale = scale }
            .onChange(of: geo.size.height, initial: true) { pageFrames.viewportHeight = geo.size.height }
            .onChange(of: zoomState.navigationCount) {
                scrollToZoomRegion(proxy: proxy, retryIfOffscreen: true)
            }
            }
        }
        .background(FolioTheme.surface(isDark: isDark))
    }

    // MARK: - Top Chrome

    @ViewBuilder
    private func topChrome(doc: NoteDocument) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // 1. TOP-LEFT: Back to Library + Files Chip (Document Properties & File Manager)
            backToLibraryButton

            Button {
                showDocumentProperties = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: doc.folderId == nil ? "house" : "folder")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(FolioTheme.accent(isDark: isDark))

                    Text(doc.title)
                        .font(FolioTheme.serifHeading(size: 16, weight: .regular))
                        .italic()
                        .foregroundColor(FolioTheme.text(isDark: isDark))
                        .lineLimit(1)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(FolioTheme.card(isDark: isDark))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(showDocumentProperties ? FolioTheme.accent(isDark: isDark) : FolioTheme.divider(isDark: isDark), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(isDark ? 0.3 : 0.08), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(PlainButtonStyle())
            .layoutPriority(-1)

            Spacer(minLength: 0)

            // 2. TOP-CENTER: Floating Toolbar Capsule
            FolioFloatingToolbarCapsule(
                isDark: isDark,
                zoomActive: zoomState.isVisible,
                snapActive: snapsToShapes,
                canEditPaper: activePage?.pdfPageIndex == nil,
                isBookmarked: activePage?.isBookmarked ?? false,
                isPdf: doc.type == .pdfDocument,
                marginVisible: doc.isMarginVisible,
                fingerDrawing: allowsFingerDrawing,
                paletteActive: isToolPickerVisible,
                onToggleZoom: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        zoomState.isVisible.toggle()
                    }
                },
                onToggleSnap: {
                    snapsToShapes.toggle()
                    if snapsToShapes {
                        flashSnapHint()
                    }
                },
                onPaperSettings: {
                    showTemplatePicker = true
                },
                onAddPage: {
                    addNewPage(atEnd: false)
                },
                onToggleBookmark: {
                    if let page = activePage {
                        store.toggleBookmark(pageId: page.id, in: doc.id)
                    }
                },
                onUndo: {
                    canvasController.undo()
                },
                onRedo: {
                    canvasController.redo()
                },
                onToggleMargin: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        store.setMarginVisible(!doc.isMarginVisible, for: doc.id)
                    }
                },
                onToggleFingerDrawing: {
                    allowsFingerDrawing.toggle()
                },
                onTogglePalette: {
                    isToolPickerVisible.toggle()
                },
                onToggleTheme: {
                    theme.toggleTheme()
                },
                onEnterFocus: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showQuickSwitcher = false
                        isChromeVisible = false
                    }
                }
            )
            .layoutPriority(1)

            Spacer(minLength: 0)

            // 3. TOP-RIGHT: Pages Chip (current page / total, opens thumbnail grid)
            Button {
                showThumbnails = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: activePage?.isBookmarked == true ? "bookmark.fill" : "doc.on.doc")
                        .font(.system(size: 13))
                        .foregroundColor(FolioTheme.accent(isDark: isDark))

                    Text("\(activePageNumber) / \(doc.pages.count)")
                        .font(.system(size: 13, weight: .medium, design: .serif))
                        .foregroundColor(FolioTheme.text(isDark: isDark))
                        .monospacedDigit()
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(FolioTheme.card(isDark: isDark))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(isDark ? 0.3 : 0.08), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(PlainButtonStyle())
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
    }

    /// "‹ Library" — the one obvious way out of a notebook. Esc on a hardware keyboard does the same.
    private var backToLibraryButton: some View {
        Button(action: onBackToLibrary) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                Text("Library")
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundColor(FolioTheme.accent(isDark: isDark))
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(FolioTheme.card(isDark: isDark))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(isDark ? 0.3 : 0.08), radius: 6, x: 0, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .keyboardShortcut(.escape, modifiers: [])
        .accessibilityLabel("Back to Library")
        .fixedSize()
    }

    private func flashSnapHint() {
        withAnimation(.easeOut(duration: 0.2)) { showSnapHint = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            withAnimation(.easeIn(duration: 0.3)) { showSnapHint = false }
        }
    }

    /// Small buttons shown in focus mode: back to the library, and bring the chrome back.
    private var exitFocusButton: some View {
        HStack {
            Button(action: onBackToLibrary) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(FolioTheme.text(isDark: isDark))
                    .frame(width: 40, height: 40)
                    .background(FolioTheme.card(isDark: isDark).opacity(0.85))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
            }
            .buttonStyle(PlainButtonStyle())
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilityLabel("Back to Library")
            .padding(.leading, 16)

            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isChromeVisible = true
                }
            } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(FolioTheme.text(isDark: isDark))
                    .frame(width: 40, height: 40)
                    .background(FolioTheme.card(isDark: isDark).opacity(0.85))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("Exit focus mode")
        }
        .padding(.trailing, 16)
        .padding(.top, 12)
    }

    // MARK: - Actions & Operations

    private func displayedPaper(for page: NotePage) -> PaperColor {
        if page.pdfPageIndex != nil { return .white }
        return isDark ? .dark : page.paperColor
    }

    private func addNewPage(atEnd: Bool) {
        guard let doc = document else { return }
        // New pages copy the paper of the nearest notebook page (PDF docs fall back to the document default).
        let reference = (atEnd ? doc.pages.last : activePage).flatMap { $0.pdfPageIndex == nil ? $0 : nil }
        let template = reference?.templateType ?? doc.defaultTemplate
        let paperColor = reference?.paperColor ?? doc.defaultPaperColor
        var insertIndex: Int? = nil
        if !atEnd, let active = activePage, let idx = doc.pages.firstIndex(where: { $0.id == active.id }) {
            insertIndex = idx + 1
        }

        if let newPage = store.addPage(to: doc.id, templateType: template, paperColor: paperColor, at: insertIndex) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            activePageId = newPage.id
            jumpToPage(newPage.id)
        }
    }

    private func jumpToPage(_ pageId: UUID) {
        activePageId = pageId
        // Let the page list update (e.g. after inserting a page) before scrolling.
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.3)) {
                scrolledPageId = pageId
            }
        }
    }

    private func refreshZoomTarget() {
        guard zoomState.isVisible, let page = activePage else { return }
        refreshZoomTarget(for: page)
    }

    private func refreshZoomTarget(for page: NotePage) {
        guard let doc = document else { return }
        activeZoomDrawing = store.loadDrawing(for: page)
        if let pdfName = doc.pdfFileName, let pdfIdx = page.pdfPageIndex {
            let pdfDoc = PDFPageBackgroundView.cachedDocument(for: store.pdfURL(for: pdfName))
            zoomState.pageSize = PageGeometry.logicalSize(for: pdfDoc?.page(at: pdfIdx))
            zoomState.leftMarginX = 0
        } else {
            zoomState.pageSize = PageGeometry.notebookSize
            zoomState.leftMarginX = 80
        }
    }

    private static let scrollSpace = "folioPageScroll"

    private func zoomLineHeight(for page: NotePage) -> CGFloat {
        page.pdfPageIndex == nil ? page.templateType.lineHeight : PaperTemplateType.blank.lineHeight
    }

    /// Screen band (in scroll-viewport coordinates) not covered by the top chrome or the zoom dock.
    private var zoomVisibleBand: ClosedRange<CGFloat> {
        let top: CGFloat = isChromeVisible ? 80 : 16
        let dockTop = pageFrames.viewportHeight - (zoomState.dockSize.height + 64)
        return top...max(top + 1, dockTop)
    }

    /// Open the zoom region on the page you're looking at, a little below the top of the visible area.
    private func placeZoomInViewport() {
        guard let doc = document else { return }
        let band = zoomVisibleBand
        let anchorY = band.lowerBound + (band.upperBound - band.lowerBound) * 0.3
        let visible = doc.pages.compactMap { page in pageFrames.frames[page.id].map { (page, $0) } }
        let target = visible.first { $0.1.minY <= anchorY && $0.1.maxY >= anchorY }
            ?? visible.max { a, b in
                let overlapA = min(a.1.maxY, band.upperBound) - max(a.1.minY, band.lowerBound)
                let overlapB = min(b.1.maxY, band.upperBound) - max(b.1.minY, band.lowerBound)
                return overlapA < overlapB
            }

        guard let (page, frame) = target else {
            refreshZoomTarget()
            return
        }
        activePageId = page.id
        refreshZoomTarget(for: page)
        let scale = max(pageFrames.scale, 0.01)
        let pageY = (anchorY - frame.minY) / scale - zoomState.regionSize.height / 2
        zoomState.moveToLine(near: pageY, lineHeight: zoomLineHeight(for: page))
    }

    /// Right / Next Line ran off the bottom of the page: carry on at the top of the next one,
    /// adding a page at the end of a notebook.
    private func continueZoomOnNextPage() {
        guard let doc = document, let page = activePage,
              let idx = doc.pages.firstIndex(where: { $0.id == page.id }) else { return }
        if idx + 1 < doc.pages.count {
            let next = doc.pages[idx + 1]
            activePageId = next.id
            refreshZoomTarget(for: next)
            zoomState.moveToPageStart(lineHeight: zoomLineHeight(for: next))
        } else if page.pdfPageIndex == nil {
            addNewPage(atEnd: true)
            if let next = store.documents.first(where: { $0.id == doc.id })?.pages.last {
                refreshZoomTarget(for: next)
                zoomState.moveToPageStart(lineHeight: zoomLineHeight(for: next))
            }
        }
    }

    /// Scroll just enough to keep the zoom region between the top chrome and the dock.
    private func scrollToZoomRegion(proxy: ScrollViewProxy, retryIfOffscreen: Bool) {
        guard zoomState.isVisible, let page = activePage else { return }
        guard let frame = pageFrames.frames[page.id] else {
            // The page isn't laid out yet (e.g. just added): bring it in, then fine-tune.
            withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(page.id, anchor: .top) }
            if retryIfOffscreen {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    scrollToZoomRegion(proxy: proxy, retryIfOffscreen: false)
                }
            }
            return
        }
        let scale = pageFrames.scale
        let band = zoomVisibleBand
        let regionTop = frame.minY + zoomState.origin.y * scale
        let regionBottom = regionTop + zoomState.regionSize.height * scale
        guard regionTop < band.lowerBound + 8 || regionBottom > band.upperBound - 8 else { return }

        // scrollTo(anchor:) lines up the same fraction of the page and the viewport, so pick the
        // fraction that puts the region's top at the desired spot.
        let desiredTop = band.lowerBound + (band.upperBound - band.lowerBound) * 0.3
        let viewport = pageFrames.viewportHeight
        let fraction: CGFloat
        if abs(frame.height - viewport) < 1 {
            fraction = 0
        } else {
            fraction = (zoomState.origin.y * scale - desiredTop) / (frame.height - viewport)
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            proxy.scrollTo(page.id, anchor: UnitPoint(x: 0.5, y: min(max(fraction, 0), 1)))
        }
    }

    private func switchDocument(to newDoc: NoteDocument) {
        withAnimation {
            showQuickSwitcher = false
        }
        if newDoc.id != documentId {
            onOpenDocument(newDoc.id)
        }
    }

    private func exportToPDF() {
        guard let doc = document, !isExporting else { return }
        isExporting = true
        Task { @MainActor in
            let url = PDFExportService.shared.exportDocumentToPDF(document: doc, store: store)
            isExporting = false
            if let url = url {
                exportedPDFURL = url
                showShareSheet = true
            }
        }
    }
}

// MARK: - Page frame tracking

/// Frames of the laid-out pages in the scroll viewport. A plain reference type so scrolling
/// doesn't re-render the editor; it's only read when the zoom region needs placing.
final class PageFrameTracker {
    var frames: [UUID: CGRect] = [:]
    var scale: CGFloat = 1
    var viewportHeight: CGFloat = 0
}

struct PageFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
