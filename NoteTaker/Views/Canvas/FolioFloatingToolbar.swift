import SwiftUI

/// The editor's floating toolbar. It only reports taps; the editor owns all the state.
struct FolioFloatingToolbarCapsule: View {
    let isDark: Bool
    let zoomActive: Bool
    let snapActive: Bool
    let canEditPaper: Bool
    let isBookmarked: Bool
    let isPdf: Bool
    let marginVisible: Bool
    let fingerDrawing: Bool
    let paletteActive: Bool

    let onToggleZoom: () -> Void
    let onToggleSnap: () -> Void
    let onPaperSettings: () -> Void
    let onAddPage: () -> Void
    let onToggleBookmark: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onToggleMargin: () -> Void
    let onToggleFingerDrawing: () -> Void
    let onTogglePalette: () -> Void
    let onToggleTheme: () -> Void
    let onEnterFocus: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            // Zoom Window (Handwriting Magnifier Dock)
            ToolbarIconButton(icon: "plus.magnifyingglass", isActive: zoomActive, isDark: isDark, label: "Zoom window", action: onToggleZoom)

            // Snap to shape: hold the pencil still at the end of a stroke
            ToolbarIconButton(icon: "square.on.circle", isActive: snapActive, isDark: isDark, label: snapActive ? "Turn off snap to shape" : "Snap to shape (hold pencil still for 2 seconds)", action: onToggleSnap)

            ToolbarDivider(isDark: isDark)

            // Page tools
            if canEditPaper {
                ToolbarIconButton(icon: "doc.text", isActive: false, isDark: isDark, label: "Paper template", action: onPaperSettings)
            }
            ToolbarIconButton(icon: "doc.badge.plus", isActive: false, isDark: isDark, label: "Add page after this one", action: onAddPage)
            ToolbarIconButton(icon: isBookmarked ? "bookmark.fill" : "bookmark", isActive: isBookmarked, isDark: isDark, label: "Bookmark page", action: onToggleBookmark)

            ToolbarDivider(isDark: isDark)

            // Undo & Redo
            ToolbarIconButton(icon: "arrow.uturn.backward", isActive: false, isDark: isDark, label: "Undo", action: onUndo)
            ToolbarIconButton(icon: "arrow.uturn.forward", isActive: false, isDark: isDark, label: "Redo", action: onRedo)

            ToolbarDivider(isDark: isDark)

            // Layout & input
            if isPdf {
                ToolbarIconButton(icon: "sidebar.right", isActive: marginVisible, isDark: isDark, label: marginVisible ? "Hide note margin" : "Show note margin", action: onToggleMargin)
            }
            ToolbarIconButton(icon: "applepencil", isActive: paletteActive, isDark: isDark, label: paletteActive ? "Hide tool palette" : "Show tool palette", action: onTogglePalette)
            ToolbarIconButton(icon: "arrow.up.left.and.arrow.down.right", isActive: false, isDark: isDark, label: "Focus mode", action: onEnterFocus)

            // Less-frequent settings
            Menu {
                Button(action: onToggleFingerDrawing) {
                    Label(fingerDrawing ? "Draw with Apple Pencil Only" : "Allow Drawing with Finger", systemImage: fingerDrawing ? "applepencil" : "hand.draw")
                }
                Button(action: onToggleTheme) {
                    Label(isDark ? "Light Mode" : "Dark Mode", systemImage: isDark ? "sun.max" : "moon")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(fingerDrawing ? FolioTheme.accent(isDark: isDark) : FolioTheme.text(isDark: isDark))
                    .frame(width: 38, height: 38)
            }
            .accessibilityLabel("More options")
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
        .background(FolioTheme.card(isDark: isDark))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(isDark ? 0.35 : 0.09), radius: 8, x: 0, y: 3)
        .fixedSize()
    }
}

struct ToolbarIconButton: View {
    let icon: String
    let isActive: Bool
    let isDark: Bool
    var label: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(isActive ? FolioTheme.accent(isDark: isDark) : FolioTheme.text(isDark: isDark))
                .frame(width: 38, height: 38)
                .background(isActive ? FolioTheme.accent(isDark: isDark).opacity(0.14) : Color.clear)
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isActive ? FolioTheme.accent(isDark: isDark) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}

struct ToolbarDivider: View {
    let isDark: Bool
    var body: some View {
        Rectangle()
            .fill(FolioTheme.divider(isDark: isDark))
            .frame(width: 1, height: 24)
            .padding(.horizontal, 4)
    }
}
