import XCTest

/// The app is launched with inert services, so it never reaches the production
/// Firebase project and Google always reports that it is not configured.
final class AuthenticationUITests: XCTestCase {

    private static let largestTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            XCUIApplication().terminate()
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor
    func testPortrait_showsTitleDescriptionAndOnlyTheGoogleButton() throws {
        let app = launchOnAuthentication()

        XCTAssertTrue(title(in: app).exists)
        XCTAssertTrue(description(in: app).exists)
        XCTAssertEqual(googleButton(in: app).label, "Continue with Google")
        XCTAssertTrue(googleButton(in: app).isHittable)
        assertOnlyGoogleButton(in: app)
        attachScreenshot("portrait")
    }

    @MainActor
    func testPortrait_centersTitleAndPlacesGoogleButtonAtBottom() throws {
        let app = launchOnAuthentication()
        let window = app.windows.firstMatch.frame

        assertLayout(in: app, window: window)
        XCTAssertLessThan(description(in: app).frame.maxY, window.height * 0.4)
        XCTAssertGreaterThan(googleButton(in: app).frame.minY, window.height * 0.7)
    }

    @MainActor
    func testLandscape_keepsTextAndButtonsOnScreen() throws {
        let app = launchOnAuthentication(landscape: true)
        let window = app.windows.firstMatch.frame

        XCTAssertTrue(title(in: app).isHittable)
        XCTAssertTrue(description(in: app).isHittable)
        XCTAssertTrue(googleButton(in: app).isHittable)
        assertOnlyGoogleButton(in: app)
        assertLayout(in: app, window: window)
        attachScreenshot("landscape")
    }

    @MainActor
    func testLargestText_googleButtonIsAtTheBottom() throws {
        let defaultHeight = defaultTitleHeight()
        let app = launchOnAuthentication(arguments: Self.largestTextArguments)
        // Guards against the text size argument being silently ignored.
        XCTAssertGreaterThan(title(in: app).frame.height, defaultHeight * 1.3)
        attachScreenshot("xxxl-portrait-top")

        assertAtBottomAfterScrolling(in: app)
        attachScreenshot("xxxl-portrait-bottom")
    }

    @MainActor
    func testLargestTextInLandscape_googleButtonIsAtTheBottom() throws {
        let app = launchOnAuthentication(arguments: Self.largestTextArguments, landscape: true)
        attachScreenshot("xxxl-landscape-top")

        assertAtBottomAfterScrolling(in: app)
        attachScreenshot("xxxl-landscape-bottom")
    }

    @MainActor
    func testGoogleNotConfigured_showsAlertAndLeavesButtonEnabled() throws {
        let app = launchOnAuthentication()

        // The second round checks that a retry works after dismissing.
        for round in 1...2 {
            googleButton(in: app).tap()

            let alert = app.alerts["Couldn't sign in"]
            XCTAssertTrue(alert.waitForExistence(timeout: 10), "round \(round)")
            XCTAssertTrue(alert.staticTexts["This sign-in method is not available yet."].exists)
            if round == 1 { attachScreenshot("google-alert") }
            alert.buttons["OK"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
            XCTAssertTrue(googleButton(in: app).isEnabled)
            XCTAssertTrue(googleButton(in: app).isHittable)
            XCTAssertTrue(app.descendants(matching: .any)["authenticationScreen"].exists)
        }
    }

    @MainActor
    func testBackButton_inPortrait_returnsToOnboarding() throws {
        let app = launchOnAuthentication()

        assertBackButtonClearOfTitle(in: app)
        attachScreenshot("back-portrait")
        backButton(in: app).tap()

        assertOnboarding(in: app)
        // The way forward still works after going back.
        app.buttons["onboardingLoginButton"].tap()
        XCTAssertTrue(backButton(in: app).waitForExistence(timeout: 10))
    }

    @MainActor
    func testBackButton_inLandscape_returnsToOnboarding() throws {
        let app = launchOnAuthentication(landscape: true)

        assertBackButtonClearOfTitle(in: app)
        attachScreenshot("back-landscape")
        backButton(in: app).tap()

        assertOnboarding(in: app)
    }

    @MainActor
    func testBackButton_atLargestText_returnsToOnboarding() throws {
        let app = launchOnAuthentication(arguments: Self.largestTextArguments)

        assertBackButtonClearOfTitle(in: app)
        backButton(in: app).tap()

        assertOnboarding(in: app)
    }

    @MainActor
    func testBackButton_atLargestTextInLandscape_returnsToOnboarding() throws {
        let app = launchOnAuthentication(arguments: Self.largestTextArguments, landscape: true)

        assertBackButtonClearOfTitle(in: app)
        attachScreenshot("back-xxxl-landscape")
        backButton(in: app).tap()

        assertOnboarding(in: app)
    }

    // MARK: - Helpers

    @MainActor
    private func backButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons["authenticationBackButton"]
    }

    @MainActor
    private func assertBackButtonClearOfTitle(in app: XCUIApplication) {
        let back = backButton(in: app)
        XCTAssertEqual(back.label, "Back")
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(back.frame))
        XCTAssertGreaterThanOrEqual(back.frame.width, 44)
        XCTAssertGreaterThanOrEqual(back.frame.height, 44)
        XCTAssertFalse(back.frame.intersects(title(in: app).frame))
        XCTAssertLessThanOrEqual(back.frame.maxY, title(in: app).frame.minY)
    }

    @MainActor
    private func assertOnboarding(in app: XCUIApplication) {
        XCTAssertTrue(app.descendants(matching: .any)["onboardingScreen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["onboardingLoginButton"].waitForExistence(timeout: 10))
        XCTAssertTrue(backButton(in: app).waitForNonExistence(timeout: 10))
    }

    @MainActor
    private func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["onboardingLoginButton"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func launchOnAuthentication(arguments: [String] = [], landscape: Bool = false) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = launch(arguments: arguments)
        let rotated = expectation(
            for: NSPredicate { _, _ in
                let frame = app.windows.firstMatch.frame
                return (frame.width > frame.height) == landscape
            },
            evaluatedWith: nil
        )
        wait(for: [rotated], timeout: 15)
        let login = app.buttons["onboardingLoginButton"]
        for _ in 0..<4 where !login.isHittable {
            drag(in: app, up: true)
        }
        login.tap()
        XCTAssertTrue(app.descendants(matching: .any)["authenticationScreen"].waitForExistence(timeout: 10))
        XCTAssertTrue(googleButton(in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["onboardingLoginButton"].waitForNonExistence(timeout: 10))
        return app
    }

    @MainActor
    private func defaultTitleHeight() -> CGFloat {
        let app = launchOnAuthentication()
        let height = title(in: app).frame.height
        app.terminate()
        return height
    }

    @MainActor
    private func assertLayout(in app: XCUIApplication, window: CGRect) {
        let headline = title(in: app).frame
        let google = googleButton(in: app).frame
        let note = limitationsNote(in: app).frame

        XCTAssertEqual(headline.midX, window.midX, accuracy: 1)
        XCTAssertEqual(description(in: app).frame.midX, window.midX, accuracy: 1)
        XCTAssertEqual(note.midX, window.midX, accuracy: 1)
        XCTAssertEqual(google.midX, window.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(google.height, 54)
        XCTAssertLessThanOrEqual(google.width, 561)
        XCTAssertLessThanOrEqual(description(in: app).frame.maxY, note.minY)
        XCTAssertLessThanOrEqual(note.maxY, google.minY)
        XCTAssertLessThanOrEqual(google.maxY, window.maxY)
        XCTAssertGreaterThan(google.maxY, window.maxY - 80)
    }

    @MainActor
    private func assertOnlyGoogleButton(in app: XCUIApplication) {
        XCTAssertEqual(
            app.buttons.allElementsBoundByIndex.map(\.identifier).sorted(),
            ["authenticationBackButton", "authenticationGoogleButton"]
        )
        XCTAssertFalse(app.buttons["Continue with Apple"].exists)
        XCTAssertFalse(app.staticTexts["Continue with Apple"].exists)
    }

    /// Scrolls to the end of the screen, where the button must be.
    @MainActor
    private func assertAtBottomAfterScrolling(in app: XCUIApplication) {
        let google = googleButton(in: app)
        assertReachable(google, in: app)
        for _ in 0..<3 {
            drag(in: app, up: true)
        }
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(google.isHittable)
        XCTAssertTrue(window.contains(google.frame), "\(google.frame) is not inside \(window)")
        XCTAssertGreaterThan(google.frame.maxY, window.maxY - 80)
        XCTAssertLessThanOrEqual(limitationsNote(in: app).frame.maxY, google.frame.minY)
        assertOnlyGoogleButton(in: app)
    }

    /// Drags along the side margin, so that no gesture ever starts on a button.
    /// The drag is short and ends with a hold: momentum would carry a low
    /// landscape screen past the button.
    @MainActor
    private func drag(in app: XCUIApplication, up: Bool) {
        let scroll = app.scrollViews.firstMatch
        // Just left of the buttons. The screen edge lies in the landscape safe
        // area, where a drag does not scroll.
        let button = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH 'Button'")).firstMatch
        let x = CGVector(dx: button.frame.minX - 12 - scroll.frame.minX, dy: 0)
        let low = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.75)).withOffset(x)
        let high = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.35)).withOffset(x)
        (up ? low : high).press(
            forDuration: 0.05, thenDragTo: up ? high : low, withVelocity: .slow, thenHoldForDuration: 0.3
        )
    }

    /// The whole button must get onto the screen, not only its hit point.
    @MainActor
    private func assertReachable(_ element: XCUIElement, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !(element.isHittable && window.contains(element.frame)) {
            drag(in: app, up: element.frame.midY > window.midY)
        }
        XCTAssertTrue(element.isHittable, "\(element) cannot be reached")
        XCTAssertTrue(window.contains(element.frame), "\(element.frame) is not inside \(window)")
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        // Lets the rotation and fade animations finish.
        _ = XCUIApplication().wait(for: .notRunning, timeout: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func title(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Your paths, saved"]
    }

    @MainActor
    private func description(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Sign in to look back at the history of your paths."]
    }

    @MainActor
    private func limitationsNote(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["authenticationLimitationsNote"]
    }

    @MainActor
    private func googleButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons["authenticationGoogleButton"]
    }
}
