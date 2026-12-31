import CoreGraphics
import XCTest
@testable import Pathfinder

@MainActor
final class WideWindowTests: XCTestCase {

    private func isWide(_ width: CGFloat, _ height: CGFloat) -> Bool {
        CGSize(width: width, height: height).isWideWindow
    }

    func testWidth_isWideFrom700Points() {
        XCTAssertFalse(isWide(699, 500))
        XCTAssertTrue(isWide(700, 500))
    }

    func testSquareOrTallerWindow_isNotWide() {
        XCTAssertFalse(isWide(800, 800))
        XCTAssertFalse(isWide(800, 801))
        XCTAssertTrue(isWide(800, 799))
    }

    func testPortraitIPad_isNotWideDespiteItsWidth() {
        XCTAssertFalse(isWide(820, 1180))
    }

    func testUnfoldedDuo_isWide() {
        XCTAssertTrue(isWide(870, 672))
    }

    func testZeroSize_isNotWide() {
        XCTAssertFalse(CGSize.zero.isWideWindow)
    }
}
