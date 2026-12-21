import SwiftUI

/// State for the Zoom Window: which region of the page is magnified, and how much.
/// All geometry is in the page's logical coordinates (see `PageGeometry`).
final class ZoomWindowState: ObservableObject {
    private static let magnificationKey = "folio.zoomMagnification"
    static let maxMagnification: CGFloat = 6

    @Published var isVisible: Bool = false
    /// Top-left corner of the magnified region on the page.
    @Published var origin: CGPoint = CGPoint(x: 80, y: 120)
    /// How much the dock enlarges the region. The region's size follows from this and the dock's size.
    @Published private(set) var magnification: CGFloat
    /// On-screen size of the dock's writing area, reported by the dock.
    @Published var dockSize: CGSize = CGSize(width: 900, height: 250) {
        didSet { setMagnification(magnification) }
    }
    @Published var autoAdvanceTriggered: Bool = false
    /// Bumped whenever the region jumps by navigation (not by dragging), so the page can scroll to follow it.
    @Published private(set) var navigationCount: Int = 0
    /// Logical size of the page being written on, used to keep the region on the page.
    @Published var pageSize: CGSize = PageGeometry.notebookSize {
        didSet { setMagnification(magnification) }
    }
    /// Where a new line starts: the ruled margin on notebook pages, the page edge on PDFs.
    var leftMarginX: CGFloat = 80

    var regionSize: CGSize {
        CGSize(width: dockSize.width / magnification, height: dockSize.height / magnification)
    }

    var targetRect: CGRect {
        CGRect(origin: origin, size: regionSize)
    }

    init() {
        let saved = CGFloat(UserDefaults.standard.double(forKey: Self.magnificationKey))
        magnification = saved > 0 ? saved : 2.8
    }

    /// Smallest magnification that still keeps the region on the page.
    private var minMagnification: CGFloat {
        max(1.2, dockSize.width / max(pageSize.width, 1), dockSize.height / max(pageSize.height, 1))
    }

    func setMagnification(_ value: CGFloat) {
        let clamped = min(max(value, minMagnification), Self.maxMagnification)
        if clamped != magnification {
            magnification = clamped
            UserDefaults.standard.set(Double(clamped), forKey: Self.magnificationKey)
        }
        clamp()
    }

    /// Resize the region on the page (keeping its top-left corner); the dock's magnification follows.
    func resizeRegion(toWidth width: CGFloat) {
        setMagnification(dockSize.width / max(width, 1))
    }

    func move(to point: CGPoint) {
        origin = point
        clamp()
    }

    /// Put the region at the start of the line nearest `y`.
    func moveToLine(near y: CGFloat, lineHeight: CGFloat) {
        let snapped = (y / lineHeight).rounded() * lineHeight
        navigate(to: CGPoint(x: leftMarginX, y: snapped))
    }

    /// Put the region at the start of the page's first line.
    func moveToPageStart(lineHeight: CGFloat) {
        navigate(to: CGPoint(x: leftMarginX, y: lineHeight))
    }

    private func navigate(to point: CGPoint) {
        move(to: point)
        navigationCount += 1
    }

    private var isAtLineEnd: Bool { origin.x + regionSize.width >= pageSize.width - 1 }
    private var isAtLineStart: Bool { origin.x <= leftMarginX + 1 }
    private var isAtPageBottom: Bool { origin.y >= pageSize.height - regionSize.height - 1 }

    /// Step right along the line; at the end of the line, wrap to the next one.
    /// Returns false when there's no room left on this page.
    @discardableResult
    func advanceRight(lineHeight: CGFloat) -> Bool {
        autoAdvanceTriggered = false
        if isAtLineEnd {
            return nextLine(lineHeight: lineHeight)
        }
        navigate(to: CGPoint(x: origin.x + regionSize.width * 0.75, y: origin.y))
        return true
    }

    /// Step left along the line; at the start of the line, go back to the end of the previous one.
    func advanceLeft(lineHeight: CGFloat) {
        autoAdvanceTriggered = false
        if isAtLineStart {
            guard origin.y - lineHeight >= 0 else { return }
            navigate(to: CGPoint(x: pageSize.width, y: origin.y - lineHeight))
        } else {
            navigate(to: CGPoint(x: max(leftMarginX, origin.x - regionSize.width * 0.75), y: origin.y))
        }
    }

    /// Returns false when there's no room left on this page.
    @discardableResult
    func nextLine(lineHeight: CGFloat) -> Bool {
        autoAdvanceTriggered = false
        guard !isAtPageBottom else { return false }
        navigate(to: CGPoint(x: leftMarginX, y: origin.y + lineHeight))
        return true
    }

    private func clamp() {
        let size = regionSize
        let maxX = max(0, pageSize.width - size.width)
        let maxY = max(0, pageSize.height - size.height)
        let clamped = CGPoint(x: min(max(0, origin.x), maxX), y: min(max(0, origin.y), maxY))
        if clamped != origin {
            origin = clamped
        }
    }
}
