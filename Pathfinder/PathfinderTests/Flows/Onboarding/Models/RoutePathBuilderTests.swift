import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class RoutePathBuilderTests: XCTestCase {

    private let zigzag = [
        CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 80),
        CGPoint(x: 160, y: 140), CGPoint(x: 160, y: 145), CGPoint(x: 300, y: 145),
    ]

    func testPath_withNoPoints_isEmpty() {
        XCTAssertTrue(RoutePathBuilder.path(through: [], cornerRadius: 12).isEmpty)
    }

    func testPath_withOnePoint_onlyMovesThere() {
        let point = CGPoint(x: 5, y: 7)

        let path = RoutePathBuilder.path(through: [point], cornerRadius: 12)

        XCTAssertEqual(elements(of: path), [.move(point)])
    }

    func testPath_withTwoPoints_isStraightLine() {
        let end = CGPoint(x: 50, y: 20)

        let path = RoutePathBuilder.path(through: [.zero, end], cornerRadius: 12)

        XCTAssertEqual(elements(of: path), [.move(.zero), .line(end)])
    }

    func testPath_withCorner_roundsItWithQuadraticBezier() {
        let path = RoutePathBuilder.path(
            through: [.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)], cornerRadius: 10
        )

        XCTAssertEqual(elements(of: path), [
            .move(.zero),
            .line(CGPoint(x: 90, y: 0)),
            .quad(to: CGPoint(x: 100, y: 10), control: CGPoint(x: 100, y: 0)),
            .line(CGPoint(x: 100, y: 100)),
        ])
    }

    func testPath_withRadiusLargerThanSegments_limitsItToHalfTheSegment() {
        let path = RoutePathBuilder.path(
            through: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 4)], cornerRadius: 500
        )

        XCTAssertEqual(elements(of: path), [
            .move(.zero),
            .line(CGPoint(x: 5, y: 0)),
            .quad(to: CGPoint(x: 10, y: 2), control: CGPoint(x: 10, y: 0)),
            .line(CGPoint(x: 10, y: 4)),
        ])
    }

    func testPath_withManyPoints_startsAndEndsAtExactEndpoints() {
        let path = RoutePathBuilder.path(through: zigzag, cornerRadius: 12)

        XCTAssertEqual(elements(of: path).first, .move(zigzag[0]))
        XCTAssertEqual(path.currentPoint, zigzag.last)
    }

    func testPath_withManyPoints_staysWithinHalfCornerRadiusOfPolyline() {
        let radius: CGFloat = 12

        let samples = samples(of: RoutePathBuilder.path(through: zigzag, cornerRadius: radius))

        XCTAssertFalse(samples.isEmpty)
        for sample in samples {
            let distance = zip(zigzag, zigzag.dropFirst())
                .map { sample.distance(toSegmentFrom: $0, to: $1) }
                .min() ?? .infinity
            XCTAssertLessThanOrEqual(distance, radius / 2 + 0.001, "at \(sample)")
        }
    }

    func testPath_withCoincidentPoints_hasOnlyFiniteCoordinates() {
        let a = CGPoint(x: 10, y: 10)
        let b = CGPoint(x: 60, y: 10)

        for points in [[a, a], [a, a, a], [a, a, b, b, b], [a, b, b, a]] {
            let path = RoutePathBuilder.path(through: points, cornerRadius: 12)

            XCTAssertTrue(samples(of: path).allSatisfy { $0.x.isFinite && $0.y.isFinite }, "\(points)")
            XCTAssertEqual(path.currentPoint, points.last)
        }
    }

    // MARK: - Helpers

    private enum Element: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case quad(to: CGPoint, control: CGPoint)
        case other
    }

    private func elements(of path: Path) -> [Element] {
        var elements: [Element] = []
        path.forEach { element in
            switch element {
            case .move(let point): elements.append(.move(point))
            case .line(let point): elements.append(.line(point))
            case .quadCurve(let point, let control): elements.append(.quad(to: point, control: control))
            default: elements.append(.other)
            }
        }
        return elements
    }

    /// Points along the drawn path, curves included.
    private func samples(of path: Path) -> [CGPoint] {
        var samples: [CGPoint] = []
        var current = CGPoint.zero
        for element in elements(of: path) {
            switch element {
            case .move(let point):
                samples.append(point)
                current = point
            case .line(let end):
                for step in 1...20 {
                    let t = CGFloat(step) / 20
                    samples.append(CGPoint(x: current.x + (end.x - current.x) * t,
                                           y: current.y + (end.y - current.y) * t))
                }
                current = end
            case .quad(let end, let control):
                for step in 1...20 {
                    let t = CGFloat(step) / 20
                    let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
                    samples.append(CGPoint(x: a * current.x + b * control.x + c * end.x,
                                           y: a * current.y + b * control.y + c * end.y))
                }
                current = end
            case .other:
                XCTFail("Unexpected path element")
            }
        }
        return samples
    }
}
