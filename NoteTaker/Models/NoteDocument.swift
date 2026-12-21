import Foundation

enum DocumentType: String, Codable, CaseIterable {
    case notebook = "Notebook"
    case pdfDocument = "PDF Document"

    var iconName: String {
        switch self {
        case .notebook: return "book.closed.fill"
        case .pdfDocument: return "doc.richtext.fill"
        }
    }
}

/// Represents a multi-page notebook or an imported PDF document.
struct NoteDocument: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var folderId: UUID?
    var type: DocumentType
    var createdDate: Date
    var updatedDate: Date
    var tags: [String]
    var isFavorite: Bool
    var coverColorHex: String
    var defaultTemplate: PaperTemplateType
    var defaultPaperColor: PaperColor
    var pages: [NotePage]
    var pdfFileName: String?
    /// Set when the document is moved to Recently Deleted; nil for live documents.
    var deletedDate: Date? = nil
    /// Whether the side note-taking margin is shown next to PDF pages (nil = default, shown).
    var showsMargin: Bool? = nil

    init(
        id: UUID = UUID(),
        title: String,
        folderId: UUID? = nil,
        type: DocumentType = .notebook,
        createdDate: Date = Date(),
        updatedDate: Date = Date(),
        tags: [String] = [],
        isFavorite: Bool = false,
        coverColorHex: String = BrandTheme.defaultColorHex,
        defaultTemplate: PaperTemplateType = .ruled,
        defaultPaperColor: PaperColor = .ivory,
        pages: [NotePage] = [],
        pdfFileName: String? = nil
    ) {
        self.id = id
        self.title = title
        self.folderId = folderId
        self.type = type
        self.createdDate = createdDate
        self.updatedDate = updatedDate
        self.tags = tags
        self.isFavorite = isFavorite
        self.coverColorHex = coverColorHex
        self.defaultTemplate = defaultTemplate
        self.defaultPaperColor = defaultPaperColor
        self.pages = pages
        self.pdfFileName = pdfFileName
    }

    var pageCount: Int {
        pages.count
    }

    var isInTrash: Bool {
        deletedDate != nil
    }

    var isMarginVisible: Bool {
        showsMargin ?? true
    }
}
