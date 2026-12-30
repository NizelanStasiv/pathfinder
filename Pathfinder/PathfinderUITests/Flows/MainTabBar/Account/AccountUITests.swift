import XCTest

/// Guest only: inert services cannot sign a user in.
final class AccountUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            XCUIApplication().terminate()
        }
    }

    @MainActor
    func testGuest_seesLoginButtonAndNoAccountActions() throws {
        let app = launchOnAccountTab()

        XCTAssertTrue(app.buttons["accountLoginButton"].isHittable)
        XCTAssertEqual(app.buttons["accountLoginButton"].label, "Log in or sign up")
        XCTAssertTrue(app.staticTexts["Sign in to look back at the history of your paths."].exists)
        XCTAssertFalse(app.buttons["accountSignOutButton"].exists)
        XCTAssertFalse(app.buttons["accountDeleteButton"].exists)
        attachScreenshot("account-guest-app")
    }

    @MainActor
    func testGuest_loginButtonOpensAuthentication_andBackReturnsToAccountTab() throws {
        let app = launchOnAccountTab()

        // The second round checks that the way there still works after Back.
        for round in 1...2 {
            app.buttons["accountLoginButton"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["authenticationScreen"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 10))

            app.buttons["authenticationBackButton"].tap()

            XCTAssertTrue(app.buttons["accountLoginButton"].waitForExistence(timeout: 10), "round \(round)")
            XCTAssertTrue(app.tabBars.buttons["Account"].isSelected, "round \(round)")
            XCTAssertTrue(app.staticTexts["Sign in to look back at the history of your paths."].exists)
            XCTAssertFalse(app.buttons["accountSignOutButton"].exists)
            XCTAssertFalse(app.descendants(matching: .any)["onboardingScreen"].exists)
        }
        attachScreenshot("account-after-back")

        app.tabBars.buttons["Main"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["mainScreen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Main"].isSelected)
        XCTAssertTrue(app.buttons["accountLoginButton"].waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testGuestAtLargestText_loginButtonOpensAuthentication() throws {
        let app = launchOnAccountTab(arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let login = app.buttons["accountLoginButton"]
        for _ in 0..<3 where !login.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        attachScreenshot("account-guest-app-xxxl")

        login.tap()

        XCTAssertTrue(app.descendants(matching: .any)["authenticationScreen"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testGuest_historyToggleIsDisabled() throws {
        let app = launchOnAccountTab()
        let toggle = app.switches["accountHistoryToggle"]

        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertFalse(toggle.isEnabled)
        XCTAssertEqual(toggle.value as? String, "0")
    }

    @MainActor
    func testTitle_isExposedOnce() throws {
        let app = launchOnAccountTab()

        assertTitleExposedOnce("Account", in: app)
    }

    @MainActor
    func testGuest_savedDataIsSpokenAsNotAvailable() throws {
        let app = launchOnAccountTab()
        let usage = app.descendants(matching: .any)["accountHistoryUsage"]

        XCTAssertTrue(usage.waitForExistence(timeout: 10))
        XCTAssertEqual(usage.label, "Saved data")
        XCTAssertEqual(usage.value as? String, "Not available")
    }

    @MainActor
    private func launchOnAccountTab(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices"] + arguments
        app.launch()
        let guest = app.buttons["onboardingGuestButton"]
        XCTAssertTrue(guest.waitForExistence(timeout: 30))
        for _ in 0..<3 where !guest.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        guest.tap()
        let tab = app.tabBars.buttons["Account"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        XCTAssertTrue(app.buttons["accountLoginButton"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        // Lets the tab animation finish.
        _ = XCUIApplication().wait(for: .notRunning, timeout: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
