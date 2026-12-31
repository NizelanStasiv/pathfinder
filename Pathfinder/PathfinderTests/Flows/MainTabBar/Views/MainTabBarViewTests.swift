import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class MainTabBarViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testTabBar_hasThreeTabsInOrder() async throws {
        let hosted = try host(MainTabBarViewModel())

        let loaded = await hosted.waitUntil { hosted.tabBarController?.tabBar.items?.count == 3 }

        XCTAssertTrue(loaded)
        XCTAssertEqual(hosted.tabBarController?.tabBar.items?.map(\.title), ["Main", "Account", "Settings"])
    }

    func testInjectedSelection_showsMatchingTabAndScreen() async throws {
        for tab in MainTab.allCases {
            let hosted = try host(MainTabBarViewModel(selectedTab: tab))

            await assertSelected(tab, in: hosted)

            hosted.tearDown()
        }
    }

    func testSelectionChange_whileHosted_updatesTabAndScreen() async throws {
        let viewModel = MainTabBarViewModel()
        let hosted = try host(viewModel)
        await assertSelected(.main, in: hosted)

        for tab in [MainTab.account, .settings, .main] {
            viewModel.selectedTab = tab
            await assertSelected(tab, in: hosted)
        }
    }

    func testAccountTab_usesTheHistoryStoreOfTheServices() async throws {
        let store = FakeRouteHistoryStore()
        store.enabledUsers = ["user-1"]
        let hosted = try HostedView(MainTabBarView(
            viewModel: MainTabBarViewModel(selectedTab: .account),
            mainScreenServices: MainScreenServices(routeHistoryStore: store),
            authenticationService: FakeAuthenticationService(currentUser: .stub())
        ))
        self.hosted = hosted

        let shown = await hosted.waitUntil {
            hosted.switches.first?.isOn == true && store.usageRequests.contains("user-1")
        }

        XCTAssertTrue(shown)
    }

    func testMainTab_listensToTheHistoryOfTheSignedInUser() async throws {
        let store = FakeRouteHistoryStore()
        let hosted = try HostedView(MainTabBarView(
            viewModel: MainTabBarViewModel(),
            mainScreenServices: MainScreenServices(routeHistoryStore: store),
            authenticationService: FakeAuthenticationService(currentUser: .stub())
        ))
        self.hosted = hosted

        let listening = await hosted.waitUntil { !store.listeners.isEmpty }

        XCTAssertTrue(listening)
        XCTAssertEqual(store.listeners.first?.userID, "user-1")
        XCTAssertEqual(store.listeners.first?.limit, RouteHistoryViewModel.pageSize)
    }

    func testSettingsTab_writesToTheInjectedAppearance() async throws {
        let appearance = AppearanceSettings()
        appearance.setDarkMode(true)
        let hosted = try HostedView(MainTabBarView(
            viewModel: MainTabBarViewModel(selectedTab: .settings),
            appearanceSettings: appearance
        ))
        self.hosted = hosted
        let shown = await hosted.waitUntil { hosted.switches.first?.isOn == true }
        XCTAssertTrue(shown)
        let toggle = try XCTUnwrap(hosted.switches.first)

        toggle.setOn(false, animated: false)
        toggle.sendActions(for: .valueChanged)

        let chosen = await hosted.waitUntil { appearance.isDarkModeEnabled == false }
        XCTAssertTrue(chosen)
    }

    private func host(_ viewModel: MainTabBarViewModel) throws -> HostedView {
        let hosted = try HostedView(MainTabBarView(viewModel: viewModel))
        self.hosted = hosted
        return hosted
    }

    private func assertSelected(
        _ tab: MainTab,
        in hosted: HostedView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let shown = await hosted.waitUntil {
            hosted.tabBarController?.selectedTab?.title == tab.title
                && hosted.visibleNavigationTitles == [tab.title]
        }

        XCTAssertTrue(
            shown,
            "Selected: \(String(describing: hosted.tabBarController?.selectedTab?.title)), "
                + "visible: \(hosted.visibleNavigationTitles)",
            file: file,
            line: line
        )
    }
}
