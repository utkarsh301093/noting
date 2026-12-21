import SwiftUI

/// Draggable frame on the page showing which region the Zoom Window is magnifying. The corner
/// handle (like an iPadOS window's) resizes the region, which sets the dock's magnification.
struct TargetBoxOverlay: View {
    @ObservedObject var state: ZoomWindowState
    let isDark: Bool

    @State private var dragStartOrigin: CGPoint?
    @State private var resizeStartWidth: CGFloat?
    @State private var isResizing = false

    init(state: ZoomWindowState, isDark: Bool) {
        self.state = state
        self.isDark = isDark
    }

    var body: some View {
        let rect = state.targetRect
        let accent = FolioTheme.accent(isDark: isDark)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .stroke(accent, lineWidth: 2.0)
                .background(accent.opacity(0.08))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            let start = dragStartOrigin ?? state.origin
                            dragStartOrigin = start
                            state.move(to: CGPoint(
                                x: start.x + value.translation.width,
                                y: start.y + value.translation.height
                            ))
                        }
                        .onEnded { _ in dragStartOrigin = nil }
                )

            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(accent)
                .clipShape(Circle())
                .position(x: rect.maxX - 10, y: rect.minY + 10)
                .allowsHitTesting(false)

            if isResizing {
                Text(String(format: "%.1f×", state.magnification))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(accent))
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
            }

            resizeHandle(accent: accent)
                .position(x: rect.maxX, y: rect.maxY)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let startWidth = resizeStartWidth ?? state.regionSize.width
                            resizeStartWidth = startWidth
                            isResizing = true
                            // Follow whichever direction the finger moves further; the box keeps the dock's shape.
                            let aspect = state.dockSize.width / max(state.dockSize.height, 1)
                            let dx = value.translation.width
                            let dy = value.translation.height * aspect
                            state.resizeRegion(toWidth: startWidth + (abs(dx) >= abs(dy) ? dx : dy))
                        }
                        .onEnded { _ in
                            resizeStartWidth = nil
                            withAnimation(.easeOut(duration: 0.2)) { isResizing = false }
                        }
                )
                .accessibilityLabel("Resize zoom region")
        }
    }

    /// A rounded corner bracket hugging the box's bottom-right corner, with a larger touch target.
    private func resizeHandle(accent: Color) -> some View {
        // The frame is centred on the corner (20, 20); the bracket sits just outside it.
        Path { path in
            path.move(to: CGPoint(x: 25, y: 4))
            path.addQuadCurve(to: CGPoint(x: 4, y: 25), control: CGPoint(x: 25, y: 25))
        }
        .stroke(accent.opacity(isResizing ? 1 : 0.85), style: StrokeStyle(lineWidth: isResizing ? 6 : 5, lineCap: .round))
        .frame(width: 40, height: 40)
        .contentShape(Rectangle())
    }
}
