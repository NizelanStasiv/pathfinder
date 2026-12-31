import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class AppRootViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testOnboardingFlow_showsOnboardingScreen() async throws {
        let hosted = try host(AppViewModel(initialFlow: .onboarding))

        await assertOnboarding(in: hosted)
    }

    func testAuthenticationFlow_showsAuthenticationScreen() async throws {
        let hosted = try host(AppViewModel(initialFlow: .authentication))

        await assertAuthentication(in: hosted)
    }

    func testMainTabBarFlow_showsTabBarWithMainScreen() async throws {
        try await assertScreen(for: .mainTabBar, title: "Main", hasTabBar: true)
    }

    func testShow_whileHosted_swapsTheVisibleScreen() async throws {
        let viewModel = AppViewModel()
        let hosted = try host(viewModel)
        await assertOnboarding(in: hosted)

        viewModel.show(.authentication)
        await assertAuthentication(in: hosted)

        viewModel.show(.mainTabBar)
        let tabBarShown = await hosted.waitUntil {
            hosted.tabBarController != nil && hosted.visibleNavigationTitles == ["Main"]
        }
        XCTAssertTrue(tabBarShown, "Visible: \(hosted.visibleNavigationTitles)")
        XCTAssertFalse(showsOnboardingButton(hosted))

        viewModel.show(.onboarding)
        await assertOnboarding(in: hosted)
    }

    func testBackFromAccount_whileHosted_showsAccountTab_andLaterEntryShowsMain() async throws {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        let hosted = try host(viewModel)
        viewModel.openAuthentication()
        await assertAuthentication(in: hosted)

        viewModel.leaveAuthentication()

        let account = await hosted.waitUntil {
            hosted.visibleNavigationTitles == ["Account"] && hosted.tabBarController?.selectedTab?.title == "Account"
        }
        XCTAssertTrue(account, "Visible: \(hosted.visibleNavigationTitles)")

        viewModel.show(.onboarding)
        await assertOnboarding(in: hosted)
        viewModel.show(.mainTabBar)

        let main = await hosted.waitUntil {
            hosted.visibleNavigationTitles == ["Main"] && hosted.tabBarController?.selectedTab?.title == "Main"
        }
        XCTAssertTrue(main, "Visible: \(hosted.visibleNavigationTitles)")
    }

    func testSignedInUser_startsOnMainTabBar() async throws {
        let service = FakeAuthenticationService(currentUser: .stub())
        let hosted = try HostedView(AppRootView(authenticationService: service))
        self.hosted = hosted

        let shown = await hosted.waitUntil { hosted.visibleNavigationTitles == ["Main"] }

        XCTAssertTrue(shown, "Visible: \(hosted.visibleNavigationTitles)")
        XCTAssertNotNil(hosted.tabBarController)
    }

    func testSignedOutUser_startsOnOnboarding() async throws {
        let hosted = try HostedView(AppRootView(authenticationService: FakeAuthenticationService()))
        self.hosted = hosted

        await assertOnboarding(in: hosted)
    }

    func testAppearanceChoice_appliesToTabBarOnly() async throws {
        let appearance = AppearanceSettings()
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        let hosted = try HostedView(AppRootView(viewModel: viewModel, appearanceSettings: appearance))
        self.hosted = hosted

        for (isDark, style) in [(true, UIUserInterfaceStyle.dark), (false, .light), (true, .dark)] {
            appearance.setDarkMode(isDark)
            let applied = await hosted.waitUntil { hosted.interfaceStyle == style }
            XCTAssertTrue(applied, "dark: \(isDark)")
        }

        viewModel.show(.authentication)

        let light = await hosted.waitUntil { hosted.interfaceStyle == .light }
        XCTAssertTrue(light, "Authentication is always light")
        await assertAuthentication(in: hosted)
    }

    private func host(_ viewModel: AppViewModel) throws -> HostedView {
        let hosted = try HostedView(AppRootView(viewModel: viewModel))
        self.hosted = hosted
        return hosted
    }

    /// The filled login capsule at the bottom is unique to onboarding. The tab
    /// bar tint uses the brand color too, but covers far less of the screen.
    private func showsOnboardingButton(_ hosted: HostedView) -> Bool {
        loginButtonCoverage(in: hosted) > 0.08
    }

    private func loginButtonCoverage(in hosted: HostedView) -> Double {
        hosted.bottomCoverage(from: UIColor(resource: .brandLight), to: UIColor(resource: .brandDark))
    }

    /// Onboarding has no navigation bar, so it is recognized by its content.
    private func assertOnboarding(
        in hosted: HostedView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let shown = await hosted.waitUntil {
            hosted.tabBarController == nil && hosted.visibleNavigationTitles.isEmpty
                && self.showsOnboardingButton(hosted)
                && hosted.recognizedText().contains("Continue as guest")
        }

        XCTAssertTrue(
            shown,
            "Login button coverage: \(loginButtonCoverage(in: hosted)), "
                + "titles: \(hosted.visibleNavigationTitles), tab bar: \(hosted.tabBarController != nil), "
                + "text: \(hosted.recognizedText())",
            file: file,
            line: line
        )
    }

    /// Authentication has no navigation bar, and its buttons look like the
    /// onboarding ones, so it is recognized by the text on screen.
    private func assertAuthentication(
        in hosted: HostedView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let shown = await hosted.waitUntil {
            guard hosted.tabBarController == nil, hosted.visibleNavigationTitles.isEmpty else { return false }
            let text = hosted.recognizedText()
            return text.contains("Your paths, saved") && text.contains("Continue with Google")
                && !text.contains("Continue with Apple") && !text.contains("Continue as guest")
        }

        XCTAssertTrue(shown, "Text on screen: \(hosted.recognizedText())", file: file, line: line)
    }

    private func assertScreen(for flow: AppFlow, title: String, hasTabBar: Bool) async throws {
        let hosted = try host(AppViewModel(initialFlow: flow))

        let shown = await hosted.waitUntil { hosted.visibleNavigationTitles == [title] }

        XCTAssertTrue(shown, "Visible: \(hosted.visibleNavigationTitles)")
        XCTAssertEqual(hosted.tabBarController != nil, hasTabBar)
        XCTAssertFalse(showsOnboardingButton(hosted))
    }
}
