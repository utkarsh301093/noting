import SwiftUI

/// Slide-out panel for jumping to another document without going back to the library.
struct FolioQuickSwitcherPanel: View {
    let currentDoc: NoteDocument
    @ObservedObject var store: DocumentStore
    let isDark: Bool
    let onClose: () -> Void
    let onSelectDoc: (NoteDocument) -> Void
    let onBackToLibrary: () -> Void

    private enum Filter: Int {
        case thisFolder, recent, favorites
    }

    @State private var filter: Filter = .thisFolder
    @State private var query: String = ""

    private var listedDocs: [NoteDocument] {
        // Typing searches every document ("Jump to any file").
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            return store.searchDocuments(matching: query)
        }
        switch filter {
        case .thisFolder: return store.documents(in: currentDoc.folderId)
        case .recent: return store.recentDocuments(limit: 20)
        case .favorites: return store.favoriteDocuments()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(spacing: 8) {
                Button(action: onBackToLibrary) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Library")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(FolioTheme.accent(isDark: isDark))
                }

                Spacer()

                Text(store.folder(for: currentDoc.folderId)?.name ?? "Home")
                    .font(FolioTheme.serifHeading(size: 18, weight: .semibold))
                    .foregroundColor(FolioTheme.text(isDark: isDark))
                    .lineLimit(1)

                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                        .frame(width: 30, height: 30)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Search Input
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                TextField("Jump to any file", text: $query)
                    .font(.system(size: 13))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(FolioTheme.card(isDark: isDark))
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            // Segmented Control
            Picker("", selection: $filter) {
                Text("This folder").tag(Filter.thisFolder)
                Text("Recent").tag(Filter.recent)
                Text("Favorites").tag(Filter.favorites)
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .disabled(!query.isEmpty)

            Divider().background(FolioTheme.divider(isDark: isDark))

            // Document List
            ScrollView {
                VStack(spacing: 0) {
                    if listedDocs.isEmpty {
                        Text(query.isEmpty ? "Nothing here yet" : "No matches")
                            .font(.system(size: 13))
                            .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                            .padding(.vertical, 30)
                    }
                    ForEach(listedDocs) { doc in
                        let isCurrent = doc.id == currentDoc.id
                        Button {
                            onSelectDoc(doc)
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(isDark ? Color(hex: "#2c2b2b") : Color(hex: "#f8f4f4"))
                                    .frame(width: 32, height: 42)
                                    .overlay(
                                        Image(systemName: doc.type == .pdfDocument ? "doc.richtext" : "pencil.line")
                                            .font(.system(size: 12))
                                            .foregroundColor(Color(hex: doc.coverColorHex))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2)
                                            .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(doc.title)
                                        .font(.system(size: 14, weight: isCurrent ? .semibold : .regular))
                                        .foregroundColor(isCurrent ? FolioTheme.accent(isDark: isDark) : FolioTheme.text(isDark: isDark))
                                        .lineLimit(1)

                                    Text("\(doc.type == .pdfDocument ? "PDF" : "Notebook") · \(doc.pageCount) pages")
                                        .font(.system(size: 11))
                                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                                }

                                Spacer()

                                if isCurrent {
                                    Text("Open")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(FolioTheme.accent(isDark: isDark).opacity(0.16))
                                        .foregroundColor(FolioTheme.accent(isDark: isDark))
                                        .cornerRadius(4)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(isCurrent ? FolioTheme.accent(isDark: isDark).opacity(0.08) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PlainButtonStyle())

                        Divider().background(FolioTheme.divider(isDark: isDark))
                    }
                }
            }

            // Bottom Action: New Notebook in this folder
            VStack {
                Button {
                    let newDoc = store.createNotebook(
                        title: "Untitled Notebook",
                        folderId: currentDoc.folderId,
                        template: .ruled,
                        paperColor: .ivory,
                        coverColorHex: BrandTheme.defaultColorHex
                    )
                    onSelectDoc(newDoc)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("New notebook in \(store.folder(for: currentDoc.folderId)?.name ?? "Home")")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(FolioTheme.accent(isDark: isDark))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(FolioTheme.accent(isDark: isDark).opacity(0.1))
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(FolioTheme.accent(isDark: isDark), lineWidth: 1))
                }
            }
            .padding(14)
            .background(FolioTheme.surface(isDark: isDark))
        }
        .frame(width: 390, height: 680)
        .background(FolioTheme.bg(isDark: isDark))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(isDark ? 0.45 : 0.16), radius: 18, x: 4, y: 8)
    }
}
