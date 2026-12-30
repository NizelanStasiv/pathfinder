import XCTest
@testable import Pathfinder

@MainActor
final class RouteGradientTests: XCTestCase {

    func testDarkness_atHeadAndAtStartOfLeg_isZero() {
        for progress in [0.0, 0.3, 1] {
            XCTAssertEqual(RouteGradient.darkness(at: progress, progress: progress), 0)
        }
        for position in [0.0, 0.5, 1] {
            XCTAssertEqual(RouteGradient.darkness(at: position, progress: 0), 0)
        }
    }

    func testDarkness_behindTheUser_growsWithDistanceUpToOne() {
        XCTAssertEqual(RouteGradient.darkness(at: 0, progress: 1), 1)
        XCTAssertEqual(RouteGradient.darkness(at: 0.25, progress: 0.75), 0.5)
    }

    func testDarkness_aheadOfTheUser_isClampedToZero() {
        XCTAssertEqual(RouteGradient.darkness(at: 0.9, progress: 0.2), 0)
    }

    func testDarkness_atFixedPosition_neverDecreasesAsProgressGrows() {
        for position in [0.0, 0.4, 1] {
            let values = stride(from: 0.0, through: 1, by: 0.01).map {
                RouteGradient.darkness(at: position, progress: $0)
            }

            XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 }, "position \(position)")
        }
    }

    func testPieceCount_withZeroNegativeOrNonFiniteLength_isOne() {
        for length in [0, -10, CGFloat.nan, .infinity, -.infinity] {
            XCTAssertEqual(RouteGradient.pieceCount(forLength: length), 1, "length \(length)")
        }
    }

    func testPieceCount_withNormalLength_roundsUpToWholePieces() {
        XCTAssertEqual(RouteGradient.pieceCount(forLength: 0.5), 1)
        XCTAssertEqual(RouteGradient.pieceCount(forLength: 4), 1)
        XCTAssertEqual(RouteGradient.pieceCount(forLength: 4.5), 2)
        XCTAssertEqual(RouteGradient.pieceCount(forLength: 400), 100)
    }
}
