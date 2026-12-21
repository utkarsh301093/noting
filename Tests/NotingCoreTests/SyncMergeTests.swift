import PencilKit
import XCTest
@testable import NotingCore

final class SyncMergeTests: XCTestCase {
    func testPagesAddedOnEitherDeviceAreKept() {
        var base = NoteDocument(title: "Notes")
        let first = NotePage(documentId: base.id, pageIndex: 0)
        let last = NotePage(documentId: base.id, pageIndex: 1)
        base.pages = [first, last]

        var older = base
        let addedThere = NotePage(documentId: base.id, pageIndex: 1)
        older.pages = [first, addedThere, last]
        var newer = base
        let addedHere = NotePage(documentId: base.id, pageIndex: 2)
        newer.title = "Renamed"
        newer.pages = [first, last, addedHere]

        let merged = SyncMerge.merge(newer: newer, older: older)
        XCTAssertEqual(merged.title, "Renamed")
        XCTAssertEqual(merged.pages.map(\.id), [first.id, addedThere.id, last.id, addedHere.id])
        XCTAssertEqual(merged.pages.map(\.pageIndex), [0, 1, 2, 3])
    }

    func testDrawingsKeepEveryStrokeOnce() throws {
        let shared = stroke(y: 10, date: 1)
        let here = PKDrawing(strokes: [shared, stroke(y: 50, date: 2)])
        let there = PKDrawing(strokes: [shared, stroke(y: 90, date: 3)])

        // Go through the file format, as synced drawings do.
        let merged = SyncMerge.merge(try PKDrawing(data: here.dataRepresentation()), try PKDrawing(data: there.dataRepresentation()))
        XCTAssertEqual(merged.strokes.count, 3)
    }

    private func stroke(y: CGFloat, date: TimeInterval) -> PKStroke {
        let points = (0..<10).map {
            PKStrokePoint(location: CGPoint(x: CGFloat($0) * 10, y: y), timeOffset: TimeInterval($0) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: date))
        return PKStroke(ink: PKInk(.pen, color: .black), path: path)
    }
}
