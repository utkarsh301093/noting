import Foundation

/// Represents a single page within a notebook or an annotated PDF.
struct NotePage: Identifiable, Codable, Equatable {
    let id: UUID
    let documentId: UUID
    var pageIndex: Int
    var templateType: PaperTemplateType
    var paperColor: PaperColor
    var drawingDataFileName: String
    var pdfPageIndex: Int?
    var isBookmarked: Bool
    var createdDate: Date
    var updatedDate: Date

    init(
        id: UUID = UUID(),
        documentId: UUID,
        pageIndex: Int,
        templateType: PaperTemplateType = .ruled,
        paperColor: PaperColor = .ivory,
        pdfPageIndex: Int? = nil,
        isBookmarked: Bool = false,
        createdDate: Date = Date(),
        updatedDate: Date = Date()
    ) {
        self.id = id
        self.documentId = documentId
        self.pageIndex = pageIndex
        self.templateType = templateType
        self.paperColor = paperColor
        self.drawingDataFileName = "\(id.uuidString).drawing"
        self.pdfPageIndex = pdfPageIndex
        self.isBookmarked = isBookmarked
        self.createdDate = createdDate
        self.updatedDate = updatedDate
    }

    /// Drawing file for the side margin shown next to PDF pages.
    var marginDrawingFileName: String {
        "\(id.uuidString)-margin.drawing"
    }
}
