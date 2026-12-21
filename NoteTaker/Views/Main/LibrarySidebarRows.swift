import SwiftUI

/// A fixed sidebar destination (Home, Recents, …) with its item count.
struct SidebarQuickRow: View {
    let icon: String
    let title: String
    let count: Int
    let isSelected: Bool
    let isDark: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundColor(isSelected ? FolioTheme.accent(isDark: isDark) : FolioTheme.text(isDark: isDark))
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(FolioTheme.text(isDark: isDark))
                Spacer()
                Text("\(count)")
                    .font(.system(size: 12))
                    .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isSelected ? FolioTheme.accent(isDark: isDark).opacity(0.12) : Color.clear)
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

/// A folder in the sidebar, with its subfolders nested below it.
struct FolioFolderTreeRow: View {
    let folder: Folder
    @ObservedObject var store: DocumentStore
    @Binding var selection: SidebarSelection
    let level: Int
    let isDark: Bool
    let actions: FolderActions

    @State private var isExpanded: Bool = true

    private var subfolders: [Folder] {
        store.subfolders(of: folder.id)
    }

    private var isSelected: Bool {
        if case .folder(let id) = selection, id == folder.id {
            return true
        }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                if level > 0 {
                    Spacer().frame(width: CGFloat(level * 16))
                }

                if !subfolders.isEmpty {
                    Button {
                        withAnimation(.spring(response: 0.25)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                } else {
                    Spacer().frame(width: 20)
                }

                Image(systemName: folder.iconName)
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: folder.colorHex).opacity(0.85))

                Text(folder.name)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? FolioTheme.accent(isDark: isDark) : FolioTheme.text(isDark: isDark))
                    .lineLimit(1)

                Spacer()

                Text("\(store.itemCount(inFolder: folder.id))")
                    .font(.system(size: 11))
                    .foregroundColor(FolioTheme.textSecondary(isDark: isDark))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ?
                FolioTheme.accent(isDark: isDark).opacity(0.12) :
                Color.clear
            )
            .cornerRadius(5)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isSelected ? FolioTheme.accent(isDark: isDark).opacity(0.4) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                actions.open(folder)
            }
            .folderContextMenu(folder, actions: actions)

            if isExpanded && !subfolders.isEmpty {
                ForEach(subfolders) { sub in
                    FolioFolderTreeRow(
                        folder: sub,
                        store: store,
                        selection: $selection,
                        level: level + 1,
                        isDark: isDark,
                        actions: actions
                    )
                }
            }
        }
    }
}
