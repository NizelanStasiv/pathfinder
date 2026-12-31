import XCTest

final class OnboardingLaunchUITests: XCTestCase {

    private static let largestTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            // A hung app would otherwise delay the rotation back.
            XCUIApplication().terminate()
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor
    func testLaunch_showsOnboardingWithoutTabBar() throws {
        let app = launch()

        assertNoTabs(in: app)
        XCTAssertFalse(app.descendants(matching: .any)["authenticationScreen"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["mainScreen"].exists)
    }

    @MainActor
    func testLaunch_showsHeadlineAndBothButtons() throws {
        let app = launch()

        XCTAssertTrue(headline(in: app).exists)
        XCTAssertEqual(loginButton(in: app).label, "Log in or sign up")
        XCTAssertEqual(guestButton(in: app).label, "Continue as guest")
        XCTAssertTrue(loginButton(in: app).isHittable)
        XCTAssertTrue(guestButton(in: app).isHittable)
    }

    @MainActor
    func testLaunch_placesHeadlineAtTopAndCapsuleButtonsAtBottom() throws {
        let app = launch()
        let window = app.windows.firstMatch.frame
        let title = headline(in: app).frame
        let login = loginButton(in: app).frame
        let guest = guestButton(in: app).frame

        XCTAssertLessThan(title.maxY, window.height * 0.3)
        XCTAssertGreaterThan(login.minY, window.height * 0.7)
        XCTAssertLessThanOrEqual(login.maxY, guest.minY)
        XCTAssertLessThanOrEqual(guest.maxY, window.maxY)
        // Equal, wide and low buttons. The rounding itself is not visible to UI tests.
        XCTAssertEqual(login.width, guest.width, accuracy: 1)
        XCTAssertEqual(login.height, guest.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(login.height, 54)
        // The centred title gives the width of the content area. It is the whole
        // window, unless a system column at the side takes part of it.
        let contentWidth = 2 * (title.midX - window.minX)
        let sideInset = window.width - contentWidth
        XCTAssertTrue(abs(sideInset) < 1 || (70...90).contains(sideInset), "side inset \(sideInset)")
        XCTAssertEqual(login.minX, window.minX + 24, accuracy: 1)
        XCTAssertEqual(login.width, contentWidth - 48, accuracy: 1)
    }

    @MainActor
    func testLoginButton_opensAuthentication() throws {
        let app = launch()

        loginButton(in: app).tap()

        assertAuthentication(in: app)
    }

    @MainActor
    func testGuestButton_opensMainTabBar() throws {
        let app = launch()

        guestButton(in: app).tap()

        assertMainTabBar(in: app)
    }

    @MainActor
    func testLandscape_loginButtonIsHittableAndOpensAuthentication() throws {
        let app = launchInLandscape()

        XCTAssertTrue(headline(in: app).isHittable)
        XCTAssertTrue(guestButton(in: app).isHittable)
        XCTAssertTrue(loginButton(in: app).isHittable)
        loginButton(in: app).tap()

        assertAuthentication(in: app)
    }

    @MainActor
    func testLandscape_guestButtonIsHittableAndOpensMainTabBar() throws {
        let app = launchInLandscape()

        XCTAssertTrue(guestButton(in: app).isHittable)
        guestButton(in: app).tap()

        assertMainTabBar(in: app)
    }

    @MainActor
    func testLargestText_loginButtonCanBeReachedAndOpensAuthentication() throws {
        let defaultApp = launch()
        let defaultHeadlineHeight = headline(in: defaultApp).frame.height
        defaultApp.terminate()
        let app = launch(arguments: Self.largestTextArguments)
        // Guards against the text size argument being silently ignored.
        XCTAssertGreaterThan(headline(in: app).frame.height, defaultHeadlineHeight * 1.5)

        scrollToHittable(loginButton(in: app), in: app)
        loginButton(in: app).tap()

        assertAuthentication(in: app)
    }

    @MainActor
    func testLargestText_guestButtonCanBeReachedAndOpensMainTabBar() throws {
        let app = launch(arguments: Self.largestTextArguments)

        scrollToHittable(guestButton(in: app), in: app)
        guestButton(in: app).tap()

        assertMainTabBar(in: app)
    }

    @MainActor
    func testLargestTextInLandscape_bothButtonsCanBeReached() throws {
        let app = launchInLandscape(arguments: Self.largestTextArguments)

        scrollToHittable(loginButton(in: app), in: app)
        scrollToHittable(guestButton(in: app), in: app)
        guestButton(in: app).tap()

        assertMainTabBar(in: app)
    }

    @MainActor
    func testLargestTextInLandscape_loginButtonOpensAuthentication() throws {
        let app = launchInLandscape(arguments: Self.largestTextArguments)

        scrollToHittable(loginButton(in: app), in: app)
        loginButton(in: app).tap()

        assertAuthentication(in: app)
    }

    @MainActor
    func testReturnFromBackground_keepsScreenAndLoginButtonWorking() throws {
        let app = launch()

        sendToBackgroundAndReturn(app)

        XCTAssertTrue(headline(in: app).isHittable)
        XCTAssertTrue(guestButton(in: app).isHittable)
        XCTAssertTrue(loginButton(in: app).isHittable)
        loginButton(in: app).tap()
        assertAuthentication(in: app)
    }

    @MainActor
    func testReturnFromBackground_keepsGuestButtonWorking() throws {
        let app = launch()

        sendToBackgroundAndReturn(app)

        XCTAssertTrue(app.descendants(matching: .any)["onboardingScreen"].exists)
        XCTAssertTrue(guestButton(in: app).isHittable)
        guestButton(in: app).tap()
        assertMainTabBar(in: app)
    }

    // MARK: - Helpers

    @MainActor
    private func sendToBackgroundAndReturn(_ app: XCUIApplication) {
        // Not the Home button: pressing it does nothing on some screen shapes.
        XCUIApplication(bundleIdentifier: "com.apple.springboard").activate()
        let left = expectation(
            for: NSPredicate { _, _ in app.state != .runningForeground },
            evaluatedWith: nil
        )
        wait(for: [left], timeout: 15)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(loginButton(in: app).waitForExistence(timeout: 10))
    }

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices"] + arguments
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["onboardingScreen"].waitForExistence(timeout: 30))
        XCTAssertTrue(loginButton(in: app).waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func launchInLandscape(arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch(arguments: arguments)
        let rotated = expectation(
            for: NSPredicate { _, _ in
                let frame = app.windows.firstMatch.frame
                return frame.width > frame.height
            },
            evaluatedWith: nil
        )
        wait(for: [rotated], timeout: 15)
        return app
    }

    @MainActor
    private func headline(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Find the shortest path"]
    }

    @MainActor
    private func loginButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons["onboardingLoginButton"]
    }

    @MainActor
    private func guestButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons["onboardingGuestButton"]
    }

    /// Large text may push a button off screen, where scrolling must reach it.
    @MainActor
    private func scrollToHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        for _ in 0..<4 where !element.isHittable {
            app.scrollViews.firstMatch.swipeDown()
        }
        XCTAssertTrue(element.isHittable, "\(element) cannot be reached")
    }

    @MainActor
    private func assertAuthentication(in app: XCUIApplication) {
        XCTAssertTrue(app.descendants(matching: .any)["authenticationScreen"].waitForExistence(timeout: 10))
        XCTAssertFalse(loginButton(in: app).exists)
        assertNoTabs(in: app)
    }

    @MainActor
    private func assertMainTabBar(in app: XCUIApplication) {
        XCTAssertTrue(app.descendants(matching: .any)["mainScreen"].waitForExistence(timeout: 10))
        XCTAssertFalse(guestButton(in: app).exists)
        XCTAssertFalse(app.descendants(matching: .any)["authenticationScreen"].exists)
    }
}
