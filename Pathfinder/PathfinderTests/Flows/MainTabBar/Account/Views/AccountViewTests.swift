import SwiftUI
import XCTest
@testable import Pathfinder

/// Hosted checks of the account screen. The screenshots are attached to the
/// report for visual review.
@MainActor
final class AccountViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    private let user = AuthenticatedUser.stub(displayName: "Alex Morgan", email: "alex@example.com")

    func testSignedIn_showsProfileAndAccountActions() async throws {
        try await check(name: "account-light", scheme: .light)
    }

    func testSignedIn_inDarkMode_showsProfileAndAccountActions() async throws {
        try await check(name: "account-dark", scheme: .dark)
    }

    func testSignedIn_atLargestText_showsEverythingByScrolling() async throws {
        let hosted = try host(FakeAuthenticationService(currentUser: user), size: .accessibility5)
        let top = await hosted.waitUntil { hosted.recognizedText().contains("Alex") }
        XCTAssertTrue(top, hosted.recognizedText())
        attach(hosted, "account-xxxl-top")

        hosted.scrollToBottom()

        let bottom = await hosted.waitUntil {
            let text = hosted.recognizedText()
            return text.contains("Sign out") && text.contains("Delete")
        }
        XCTAssertTrue(bottom, hosted.recognizedText())
        attach(hosted, "account-xxxl-bottom")
    }

    func testGuest_showsLoginButtonOnly() async throws {
        let hosted = try host(FakeAuthenticationService())

        let shown = await hosted.waitUntil { hosted.recognizedText().contains("Log in or sign up") }

        XCTAssertTrue(shown, hosted.recognizedText())
        XCTAssertFalse(hosted.recognizedText().contains("Sign out"))
        XCTAssertFalse(hosted.recognizedText().contains("Delete account"))
        attach(hosted, "account-guest")
    }

    func testDeletion_showsSpinnerThenGuestContent() async throws {
        let service = FakeAuthenticationService(currentUser: user)
        let viewModel = AccountViewModel(authenticationService: service)
        let hosted = try HostedView(AccountView(viewModel: viewModel))
        self.hosted = hosted
        let loaded = await hosted.waitUntil { hosted.recognizedText().contains("Alex") }
        XCTAssertTrue(loaded, hosted.recognizedText())
        hosted.scrollToBottom()
        let idle = await hosted.waitUntil { hosted.recognizedText().contains("Delete account") }
        XCTAssertTrue(idle, hosted.recognizedText())
        let reached = expectation(description: "deletion running")
        service.deletionGate.onReached = { reached.fulfill() }

        let deletion = Task { await viewModel.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        let busy = await hosted.waitUntil { !hosted.recognizedText().contains("Delete account") }
        XCTAssertTrue(busy, hosted.recognizedText())
        attach(hosted, "account-deleting")
        XCTAssertTrue(showsSpinner(hosted), "The spinner check below would prove nothing")
        service.deletionGate.open()
        let deleted = await deletion.value

        XCTAssertTrue(deleted)
        let guest = await hosted.waitUntil {
            hosted.scrollToTop()
            let text = hosted.recognizedText()
            return text.contains("Log in or sign up") && !text.contains("Sign out")
                && !text.contains("Delete account") && !text.contains("Alex Morgan")
                && !self.showsSpinner(hosted)
        }
        XCTAssertTrue(guest, hosted.recognizedText())
        XCTAssertEqual(hosted.visibleNavigationTitles, ["Account"])
        attach(hosted, "account-after-deletion")
    }

    func testGuest_historyToggleIsShownButDisabled() async throws {
        let hosted = try host(FakeAuthenticationService())

        let shown = await hosted.waitUntil {
            hosted.scrollToBottom()
            return hosted.switches.count == 1 && hosted.recognizedText().contains("Sign in to save")
        }

        XCTAssertTrue(shown, hosted.recognizedText())
        XCTAssertEqual(hosted.switches.first?.isEnabled, false)
        XCTAssertEqual(hosted.switches.first?.isOn, false)
    }

    func testSignedIn_historyToggleIsEnabledShowsUsageAndWritesTheChoice() async throws {
        let store = FakeRouteHistoryStore()
        store.usageByUser[user.id] = RouteHistoryUsage(count: 7, sizeInBytes: 2_000)
        let viewModel = AccountViewModel(
            authenticationService: FakeAuthenticationService(currentUser: user),
            routeHistoryStore: store
        )
        let hosted = try HostedView(AccountView(viewModel: viewModel))
        self.hosted = hosted
        let shown = await hosted.waitUntil {
            hosted.switches.count == 1 && hosted.recognizedText().contains("7 paths")
        }
        XCTAssertTrue(shown, hosted.recognizedText())
        let toggle = try XCTUnwrap(hosted.switches.first)
        XCTAssertTrue(toggle.isEnabled)
        XCTAssertFalse(toggle.isOn)

        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)

        let saved = await hosted.waitUntil { store.enabledUsers == [self.user.id] }
        XCTAssertTrue(saved)
        attach(hosted, "account-history-on")
    }

    // MARK: - Premium card

    func testPremiumCard_isShownToAGuestAndToASignedInUser() async throws {
        for service in [FakeAuthenticationService(), FakeAuthenticationService(currentUser: user)] {
            let hosted = try host(service)

            let shown = await hosted.waitUntil {
                let text = self.joinedText(hosted)
                return text.contains("Pathfinder Pro") && text.contains("test subscription gives you")
            }

            XCTAssertTrue(shown, hosted.recognizedText())
            XCTAssertFalse(joinedText(hosted).contains("Your plan is active"))
            attach(hosted, "account-premium-card")
            hosted.tearDown()
        }
    }

    func testPremiumCard_followsAnActivationWhileHosted() async throws {
        let premium = PremiumStatus(store: FakePremiumStore())
        let viewModel = AccountViewModel(
            authenticationService: FakeAuthenticationService(currentUser: user),
            premiumStatus: premium
        )
        let hosted = try HostedView(AccountView(viewModel: viewModel))
        self.hosted = hosted
        let inactive = await hosted.waitUntil { self.joinedText(hosted).contains("test subscription gives you") }
        XCTAssertTrue(inactive, hosted.recognizedText())

        try await premium.activate(.pro, for: user.id)

        let active = await hosted.waitUntil { self.joinedText(hosted).contains("Your plan is active") }
        XCTAssertTrue(active, hosted.recognizedText())
        attach(hosted, "account-premium-active")
    }

    func testHistoryCardCaption_namesBothLimits() async throws {
        let hosted = try HostedView(AccountHistoryCard(isAvailable: true, isSaving: .constant(true), usage: "1 path"))
        self.hosted = hosted

        let shown = await hosted.waitUntil {
            let text = self.joinedText(hosted)
            return text.contains("the newest 10 are shown") && text.contains("100 with Pro")
                && text.contains("saved but hidden")
        }

        XCTAssertTrue(shown, hosted.recognizedText())
    }

    func testRootView_passesThePremiumStatusToTheAccountTab() async throws {
        let store = FakePremiumStore()
        let premium = PremiumStatus(store: store)
        // Cached up front, so that only the passing of the status is tested here.
        try await premium.activate(.pro, for: user.id)
        let hosted = try HostedView(AppRootView(
            authenticationService: FakeAuthenticationService(currentUser: user),
            premiumStatus: premium
        ))
        self.hosted = hosted
        let loaded = await hosted.waitUntil { hosted.tabBarController?.tabs.count == 3 }
        XCTAssertTrue(loaded)

        let tabBar = try XCTUnwrap(hosted.tabBarController)
        tabBar.selectedTab = tabBar.tabs[1]

        let active = await hosted.waitUntil { self.joinedText(hosted).contains("Your plan is active") }
        XCTAssertTrue(active, hosted.recognizedText())
    }

    private func joinedText(_ hosted: HostedView) -> String {
        hosted.recognizedText().replacingOccurrences(of: "\n", with: " ")
    }

    private func showsSpinner(_ hosted: HostedView) -> Bool {
        hosted.viewClassNames.contains { $0.contains("ActivityIndicator") }
    }

    func testAccountTab_ofSignedInUser_showsSignedInContent() async throws {
        let hosted = try HostedView(MainTabBarView(
            viewModel: MainTabBarViewModel(selectedTab: .account),
            authenticationService: FakeAuthenticationService(currentUser: user)
        ))
        self.hosted = hosted

        await assertSignedIn(hosted)
    }

    func testRootView_passesTheServiceToTheAccountTab() async throws {
        let hosted = try HostedView(AppRootView(authenticationService: FakeAuthenticationService(currentUser: user)))
        self.hosted = hosted
        let loaded = await hosted.waitUntil { hosted.tabBarController?.tabs.count == 3 }
        XCTAssertTrue(loaded)

        let tabBar = try XCTUnwrap(hosted.tabBarController)
        tabBar.selectedTab = tabBar.tabs[1]

        await assertSignedIn(hosted)
    }

    private func check(name: String, scheme: ColorScheme) async throws {
        let hosted = try host(FakeAuthenticationService(currentUser: user), scheme: scheme)
        await assertSignedIn(hosted)
        attach(hosted, name)
    }

    private func host(
        _ service: FakeAuthenticationService,
        scheme: ColorScheme = .light,
        size: DynamicTypeSize = .large
    ) throws -> HostedView {
        let view = AccountView(viewModel: AccountViewModel(authenticationService: service))
            .preferredColorScheme(scheme)
            .dynamicTypeSize(size)
        let hosted = try HostedView(view)
        self.hosted = hosted
        return hosted
    }

    private func assertSignedIn(
        _ hosted: HostedView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let top = await hosted.waitUntil {
            let text = hosted.recognizedText()
            return ["Alex Morgan", "alex@example.com"].allSatisfy(text.contains)
        }
        XCTAssertTrue(top, hosted.recognizedText(), file: file, line: line)
        XCTAssertFalse(hosted.recognizedText().contains("Log in or sign up"), file: file, line: line)

        hosted.scrollToBottom()

        let bottom = await hosted.waitUntil {
            let text = hosted.recognizedText()
            return ["Sign out", "Delete account"].allSatisfy(text.contains)
        }
        XCTAssertTrue(bottom, hosted.recognizedText(), file: file, line: line)
        XCTAssertFalse(hosted.recognizedText().contains("Log in or sign up"), file: file, line: line)
    }

    private func attach(_ hosted: HostedView, _ name: String) {
        let attachment = XCTAttachment(image: hosted.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
