import Foundation

/// Represents a folder or subfolder in the hierarchical organization system.
struct Folder: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    var parentId: UUID?
    var colorHex: String
    var iconName: String
    var createdDate: Date
    var updatedDate: Date

    init(
        id: UUID = UUID(),
        name: String,
        parentId: UUID? = nil,
        colorHex: String = BrandTheme.defaultColorHex,
        iconName: String = "folder.fill",
        createdDate: Date = Date(),
        updatedDate: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.parentId = parentId
        self.colorHex = colorHex
        self.iconName = iconName
        self.createdDate = createdDate
        self.updatedDate = updatedDate
    }
}
