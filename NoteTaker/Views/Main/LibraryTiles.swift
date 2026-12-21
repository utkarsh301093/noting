import SwiftUI

/// A folder in the main pane's folder strip.
struct FolioFolderCard: View {
    let folder: Folder
    @ObservedObject var store: DocumentStore
    let isDark: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: folder.iconName)
                    .font(.system(size: 20))
                    .foregroundColor(Color(hex: folder.colorHex).opacity(0.85))
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name)
                        .font(FolioTheme.serifHeading(size: 15, weight: .semibold))
                        .foregroundColor(FolioTheme.text(isDark: isDark))
                        .lineLimit(1)

                    let count = store.itemCount(inFolder: folder.id)
                    Text("\(count) \(count == 1 ? "item" : "items")")
                        .font(.system(size: 11))
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(width: 190, height: 60)
            .background(FolioTheme.card(isDark: isDark))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(FolioTheme.divider(isDark: isDark), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(PlainButtonStyle())
    }
}

/// A notebook or PDF in the library grid.
struct FolioDocumentTile<MenuItems: View>: View {
    let document: NoteDocument
    let subtitle: String
    let isDark: Bool
    let isSelectMode: Bool
    let isSelected: Bool
    let onSelect: () -> Void
    @ViewBuilder let menuItems: () -> MenuItems

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                // 3:4 Aspect Ratio Paper Thumbnail
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isDark ? Color(hex: "#232222") : Color(hex: "#f8f4f4"))
                        .overlay(
                            // Ruled lines pattern on paper
                            VStack(spacing: 6) {
                                ForEach(0..<14, id: \.self) { _ in
                                    Rectangle()
                                        .fill(isDark ? Color(hex: "#343232") : Color(hex: "#e4dfdf"))
                                        .frame(height: 1)
                                }
                            }
                            .padding(.top, 14)
                            .padding(.horizontal, 10)
                        )
                        .overlay(
                            // Title written on the page
                            VStack(alignment: .leading, spacing: 4) {
                                Text(document.title)
                                    .font(FolioTheme.serifHeading(size: 13, weight: .semibold))
                                    .foregroundColor(isDark ? Color(hex: "#9bb4eb") : Color(hex: "#2A3F70"))
                                    .lineLimit(2)
                                    .padding(.top, 14)
                                    .padding(.horizontal, 12)
                                Spacer()
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isSelected ? FolioTheme.accent(isDark: isDark) : FolioTheme.divider(isDark: isDark), lineWidth: isSelected ? 2.5 : 1)
                        )
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .shadow(color: Color.black.opacity(isDark ? 0.3 : 0.08), radius: 4, x: 0, y: 2)
                        .opacity(document.isInTrash ? 0.6 : 1)

                    if document.type == .pdfDocument {
                        Text("PDF")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(FolioTheme.accent(isDark: isDark).opacity(0.18))
                            .foregroundColor(FolioTheme.accent(isDark: isDark))
                            .cornerRadius(3)
                            .padding(8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelectMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundColor(isSelected ? FolioTheme.accent(isDark: isDark) : FolioTheme.textSecondary(isDark: isDark))
                            .background(Circle().fill(FolioTheme.card(isDark: isDark)).padding(2))
                            .padding(8)
                    } else if document.isFavorite && !document.isInTrash {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12))
                            .foregroundColor(FolioTheme.accent(isDark: isDark))
                            .padding(10)
                    }
                }

                // Metadata below
                VStack(alignment: .leading, spacing: 2) {
                    Text(document.title)
                        .font(FolioTheme.serifHeading(size: 14.5, weight: .semibold))
                        .foregroundColor(FolioTheme.text(isDark: isDark))
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .contextMenu {
            if !isSelectMode {
                menuItems()
            }
        }
    }
}

/// Creates and opens a ruled notebook in one tap.
struct FolioBlankNotebookTile: View {
    let isDark: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                // Dashed outline 3:4 tile
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isDark ? Color(hex: "#504e4e") : Color(hex: "#bab6b6"),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                        )
                        .background(isDark ? Color(hex: "#1e1d1d").opacity(0.4) : Color.white.opacity(0.3))
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)

                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(FolioTheme.accent(isDark: isDark))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Blank notebook")
                        .font(FolioTheme.serifHeading(size: 14.5, weight: .semibold))
                        .foregroundColor(FolioTheme.accent(isDark: isDark))

                    Text("Ruled · tap to start writing")
                        .font(.system(size: 11))
                        .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}
