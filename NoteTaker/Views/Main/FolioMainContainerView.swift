import SwiftUI

/// Root view: shows the library, or the editor while a document is open.
struct FolioMainContainerView: View {
    @StateObject private var theme = ThemeManager.shared
    @State private var activeDocumentId: UUID? = nil
    /// Kept here (not in the library) so closing a document returns to the folder, Recents,
    /// Favorites or search the user opened it from; the library view is rebuilt each time.
    @State private var librarySelection: SidebarSelection = .home

    init() {}

    var body: some View {
        ZStack {
            if let docId = activeDocumentId {
                FolioImmersiveEditorView(
                    documentId: docId,
                    onBackToLibrary: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            activeDocumentId = nil
                        }
                    },
                    onOpenDocument: { newId in
                        activeDocumentId = newId
                    }
                )
                .id(docId) // fresh editor state (scroll position, zoom target) per document
                .transition(.opacity)
            } else {
                FolioLibraryView(activeDocumentId: $activeDocumentId, sidebarSelection: $librarySelection)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(theme.isDarkMode ? .dark : .light)
    }
}
