import XCTest

/// Inert services keep the choice in memory, so nothing outlives the run.
final class SettingsUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            XCUIApplication().terminate()
        }
    }

    @MainActor
    func testTitle_isExposedOnce() throws {
        let app = launchOnSettingsTab()

        assertTitleExposedOnce("Settings", in: app)
    }

    @MainActor
    func testDarkModeToggle_flipsBothWays() throws {
        let app = launchOnSettingsTab()
        let toggle = app.switches["settingsDarkModeToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let initial = try XCTUnwrap(toggle.value as? String)

        for expected in [initial == "0" ? "1" : "0", initial] {
            // The knob: the middle of the row is only the label.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()

            let flipped = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", expected), object: toggle
            )
            wait(for: [flipped], timeout: 10)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "settings-switch-\(expected)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    @MainActor
    private func launchOnSettingsTab() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices"]
        app.launch()
        let guest = app.buttons["onboardingGuestButton"]
        XCTAssertTrue(guest.waitForExistence(timeout: 30))
        for _ in 0..<3 where !guest.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        guest.tap()
        let tab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        return app
    }
}
