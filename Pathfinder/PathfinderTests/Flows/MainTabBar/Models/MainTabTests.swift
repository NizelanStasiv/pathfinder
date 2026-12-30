import UIKit
import XCTest
@testable import Pathfinder

@MainActor
final class MainTabTests: XCTestCase {

    func testAllCases_areMainAccountSettingsInOrder() {
        XCTAssertEqual(MainTab.allCases, [.main, .account, .settings])
    }

    func testID_isUniqueForEveryTab() {
        XCTAssertEqual(Set(MainTab.allCases.map(\.id)).count, MainTab.allCases.count)
    }

    func testTitle_isExpectedAndNonEmpty() {
        XCTAssertEqual(MainTab.allCases.map(\.title), ["Main", "Account", "Settings"])
        XCTAssertFalse(MainTab.allCases.contains { $0.title.isEmpty })
    }

    func testSystemImage_resolvesToSFSymbol() {
        for tab in MainTab.allCases {
            XCTAssertNotNil(UIImage(systemName: tab.systemImage), "Missing symbol: \(tab.systemImage)")
        }
    }
}
