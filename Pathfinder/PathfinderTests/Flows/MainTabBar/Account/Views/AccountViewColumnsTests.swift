import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class AccountViewColumnsTests: XCTestCase {

    private let unfolded = CGSize(width: 870, height: 672)

    private func usesTwoColumns(_ size: CGSize, _ textSize: DynamicTypeSize = .large) -> Bool {
        AccountView.usesTwoColumns(containerSize: size, dynamicTypeSize: textSize)
    }

    func testWideWindow_usesTwoColumns() {
        XCTAssertTrue(usesTwoColumns(unfolded))
        // The largest size that is not an accessibility size.
        XCTAssertTrue(usesTwoColumns(unfolded, .xxxLarge))
    }

    func testPortraitIPad_usesOneColumn() {
        XCTAssertFalse(usesTwoColumns(CGSize(width: 820, height: 1180)))
    }

    func testFoldedDuo_usesOneColumn() {
        XCTAssertFalse(usesTwoColumns(CGSize(width: 392, height: 696)))
    }

    func testAccessibilityTextSize_usesOneColumn() {
        XCTAssertFalse(usesTwoColumns(unfolded, .accessibility1))
        XCTAssertFalse(usesTwoColumns(unfolded, .accessibility5))
    }
}
