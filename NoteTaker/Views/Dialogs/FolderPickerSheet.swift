import SwiftUI

/// Lets the user pick a destination folder when moving documents or folders.
struct FolderPickerSheet: View {
    let currentFolderId: UUID?
    @ObservedObject var store: DocumentStore
    let isDark: Bool
    /// Folders that can't be chosen (e.g. a folder being moved and its own subfolders).
    var excludedFolderIds: Set<UUID> = []
    var title: String = "Move to Folder"
    let onSelect: (UUID?) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Home Option
                Button {
                    onSelect(nil)
                } label: {
                    HStack {
                        Image(systemName: "house.fill")
                            .foregroundColor(FolioTheme.accent(isDark: isDark))
                        Text("Home (top level)")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(FolioTheme.text(isDark: isDark))
                        Spacer()
                        if currentFolderId == nil {
                            Image(systemName: "checkmark")
                                .foregroundColor(FolioTheme.accent(isDark: isDark))
                        }
                    }
                    .padding(.vertical, 4)
                }

                // All Folders, indented by nesting
                Section(header: Text("FOLDERS")) {
                    ForEach(store.folderTree()) { entry in
                        let isExcluded = excludedFolderIds.contains(entry.folder.id)
                        Button {
                            onSelect(entry.folder.id)
                        } label: {
                            HStack {
                                Image(systemName: "folder")
                                    .foregroundColor(FolioTheme.accent(isDark: isDark))
                                Text(entry.folder.name)
                                    .font(.system(size: 15))
                                    .foregroundColor(FolioTheme.text(isDark: isDark))
                                Spacer()
                                if currentFolderId == entry.folder.id {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(FolioTheme.accent(isDark: isDark))
                                }
                            }
                            .padding(.leading, CGFloat(entry.depth) * 18)
                            .padding(.vertical, 4)
                            .opacity(isExcluded ? 0.35 : 1)
                        }
                        .disabled(isExcluded)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(FolioTheme.accent(isDark: isDark))
                }
            }
        }
    }
}
