import Foundation
import PencilKit

/// Combines two versions of a file that changed on two devices before either one synced.
enum SyncMerge {
    /// The newer document, plus any pages only the older one has (added on the other device),
    /// inserted after the page they followed there.
    static func merge(newer: NoteDocument, older: NoteDocument) -> NoteDocument {
        var result = newer
        let known = Set(newer.pages.map(\.id))
        for (index, page) in older.pages.enumerated() where !known.contains(page.id) {
            let previousId = index > 0 ? older.pages[index - 1].id : nil
            let insertAt = previousId.flatMap { id in result.pages.firstIndex { $0.id == id }.map { $0 + 1 } } ?? result.pages.count
            result.pages.insert(page, at: insertAt)
        }
        for i in result.pages.indices {
            result.pages[i].pageIndex = i
        }
        return result
    }

    /// All strokes of both drawings, without the ones they share.
    static func merge(_ a: PKDrawing, _ b: PKDrawing) -> PKDrawing {
        func key(_ stroke: PKStroke) -> String {
            let bounds = stroke.renderBounds
            return "\(stroke.path.creationDate.timeIntervalSinceReferenceDate)|\(stroke.path.count)|\(stroke.ink.inkType.rawValue)|\(bounds.origin.x),\(bounds.origin.y),\(bounds.width),\(bounds.height)"
        }
        var seen = Set(a.strokes.map(key))
        var strokes = a.strokes
        for stroke in b.strokes where seen.insert(key(stroke)).inserted {
            strokes.append(stroke)
        }
        return PKDrawing(strokes: strokes)
    }
}
