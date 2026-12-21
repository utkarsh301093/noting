import XCTest
@testable import NotingCore

final class ShapeSnapperTests: XCTestCase {
    func testNearlyHorizontalLineBecomesHorizontal() throws {
        let (outline, shape) = try XCTUnwrap(ShapeSnapper.recognize(sketch([CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 12)])))
        XCTAssertEqual(shape, .line)
        XCTAssertEqual(outline.first!.y, outline.last!.y, accuracy: 0.001)
    }

    func testCircle() {
        XCTAssertEqual(shape(of: ellipse(rx: 100, ry: 100)), .circle)
    }

    func testEllipse() {
        XCTAssertEqual(shape(of: ellipse(rx: 150, ry: 70)), .ellipse)
    }

    func testTriangle() {
        XCTAssertEqual(shape(of: sketch(closed([(0, 200), (120, 0), (240, 200)]))), .triangle)
    }

    func testRectangleGetsSquareCorners() throws {
        let points = sketch(closed([(0, 0), (240, 6), (238, 140), (-3, 136)]))
        let (outline, shape) = try XCTUnwrap(ShapeSnapper.recognize(points))
        XCTAssertEqual(shape, .rectangle)
        XCTAssertEqual(outline[0].y, outline[1].y, accuracy: 0.001)
        XCTAssertEqual(outline[1].x, outline[2].x, accuracy: 0.001)
    }

    func testAngle() {
        XCTAssertEqual(shape(of: sketch([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 150), CGPoint(x: 200, y: 0)])), .polyline(segments: 2))
    }

    func testHandwritingIsLeftAlone() {
        XCTAssertNil(shape(of: ellipse(rx: 6, ry: 6)), "Too small to be a shape")
        let scribble = (0..<200).map { i -> CGPoint in
            let t = CGFloat(i) / 10
            return CGPoint(x: t * 12, y: sin(t * 2) * 40)
        }
        XCTAssertNil(shape(of: scribble))
    }

    // MARK: Helpers

    private func shape(of points: [CGPoint]) -> ShapeSnapper.Shape? {
        ShapeSnapper.recognize(points)?.1
    }

    private func closed(_ corners: [(CGFloat, CGFloat)]) -> [CGPoint] {
        (corners + [corners[0]]).map { CGPoint(x: $0.0, y: $0.1) }
    }

    /// Points along straight segments, with a small repeatable wobble like a hand would add.
    private func sketch(_ corners: [CGPoint]) -> [CGPoint] {
        zip(corners, corners.dropFirst()).flatMap { a, b in
            (0..<40).map { step -> CGPoint in
                let t = CGFloat(step) / 40
                return CGPoint(x: a.x + (b.x - a.x) * t + wobble(step), y: a.y + (b.y - a.y) * t + wobble(step + 7))
            }
        }
    }

    private func ellipse(rx: CGFloat, ry: CGFloat) -> [CGPoint] {
        (0...120).map { step in
            let angle = CGFloat(step) / 120 * 2 * .pi
            return CGPoint(x: rx * cos(angle) + wobble(step), y: ry * sin(angle) + wobble(step + 7))
        }
    }

    private func wobble(_ step: Int) -> CGFloat { sin(CGFloat(step) * 1.7) * 1.2 }
}
