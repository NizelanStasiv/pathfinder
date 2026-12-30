import Observation
import XCTest
@testable import Pathfinder

@MainActor
final class MainTabBarViewModelTests: XCTestCase {

    func testInit_withoutArgument_selectsMainTab() {
        XCTAssertEqual(MainTabBarViewModel().selectedTab, .main)
    }

    func testInit_withSelectedTab_usesInjectedTab() {
        for tab in MainTab.allCases {
            XCTAssertEqual(MainTabBarViewModel(selectedTab: tab).selectedTab, tab)
        }
    }

    func testSelectedTab_whenChanged_storesNewValue() {
        let viewModel = MainTabBarViewModel()

        for tab in [MainTab.account, .settings, .main] {
            viewModel.selectedTab = tab
            XCTAssertEqual(viewModel.selectedTab, tab)
        }
    }

    func testSelectedTab_whenChanged_notifiesObservers() {
        let viewModel = MainTabBarViewModel()
        let changed = expectation(description: "selectedTab observation fired")
        withObservationTracking {
            _ = viewModel.selectedTab
        } onChange: {
            changed.fulfill()
        }

        viewModel.selectedTab = .settings

        wait(for: [changed], timeout: 1)
    }
}
