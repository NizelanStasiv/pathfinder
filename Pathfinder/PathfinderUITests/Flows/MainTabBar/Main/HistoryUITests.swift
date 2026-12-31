import XCTest

/// The history dropdown, with the in-memory sample history of 15 paths, and the
/// offer to save, with an empty one.
final class HistoryUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            XCUIDevice.shared.orientation = .portrait
            XCUIApplication().terminate()
        }
    }

    @MainActor
    func testGuest_historyButtonIsDisabled() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices"]
        app.launch()
        let guest = app.buttons["onboardingGuestButton"]
        XCTAssertTrue(guest.waitForExistence(timeout: 30))
        for _ in 0..<3 where !guest.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        guest.tap()

        let history = app.buttons["historyPicker"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        XCTAssertFalse(history.isEnabled)
        XCTAssertEqual(history.value as? String, "Unavailable. Sign in to see your history.")
    }

    @MainActor
    func testPanel_layoutScrollingOutsideTapAndSelection() throws {
        let app = launchSignedIn()
        let history = app.buttons["historyPicker"]
        let transport = app.buttons["transportPicker"]
        XCTAssertLessThan(transport.frame.maxX, history.frame.minX)

        let list = openHistory(app)
        XCTAssertLessThanOrEqual(list.frame.height, app.windows.firstMatch.frame.height / 2)
        let rows = app.buttons.matching(identifier: "historyRow")
        XCTAssertGreaterThan(rows.count, 0)
        attachScreenshot("history-open")

        // Without Pro, 10 of the 15 are shown. The last is below the panel until
        // it is scrolled to.
        XCTAssertEqual(rows.count, 10)
        let last = rows.element(boundBy: 9)
        XCTAssertTrue(last.exists)
        XCTAssertFalse(last.isHittable)
        for _ in 0..<8 where !last.isHittable {
            list.swipeUp()
        }
        XCTAssertTrue(last.isHittable)

        // Outside the panel: it closes and the tap does not reach the map.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)).tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["routePanel"].exists)

        openHistory(app)
        rows.element(boundBy: 0).tap()

        XCTAssertTrue(app.staticTexts["savedPathDate"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["savedPathDate"].label.hasPrefix("Saved path"))
        XCTAssertTrue(app.staticTexts["routeDuration"].exists || app.otherElements["routeDuration"].exists)
        XCTAssertFalse(list.exists)
        attachScreenshot("history-selected")
    }

    @MainActor
    func testHiddenPaths_appearAfterSubscribingFromTheFooter() throws {
        let app = launchSignedIn()
        let list = openHistory(app)
        let rows = app.buttons.matching(identifier: "historyRow")
        XCTAssertTrue(waitForCount(10, of: rows), "\(rows.count)")
        let message = app.staticTexts["historyHiddenMessage"]
        XCTAssertTrue(message.exists, app.debugDescription)
        XCTAssertEqual(message.label, "Older paths are hidden. Pathfinder Pro shows up to 100.")
        let offer = app.buttons["historyProButton"]
        XCTAssertTrue(offer.exists)
        for _ in 0..<8 where !offer.isHittable {
            list.swipeUp()
        }
        attachScreenshot("history-hidden-footer")

        offer.tap()

        XCTAssertTrue(app.descendants(matching: .any)["subscriptionScreen"].waitForExistence(timeout: 10))
        let subscribe = app.buttons["subscriptionPurchaseButton"]
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10))
        for _ in 0..<3 where !subscribe.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        subscribe.tap()
        let alert = app.alerts["Test subscription"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["Continue"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["subscriptionActiveState"].waitForExistence(timeout: 10),
            app.debugDescription
        )
        app.buttons["subscriptionCloseButton"].tap()
        XCTAssertTrue(subscribe.waitForNonExistence(timeout: 10))

        XCTAssertTrue(waitUntilEnabled(app.buttons["historyPicker"]))
        openHistory(app)
        XCTAssertTrue(waitForCount(15, of: rows), "\(rows.count)")
        XCTAssertFalse(message.exists)
        XCTAssertFalse(offer.exists)
        attachScreenshot("history-after-subscribing")
    }

    @MainActor
    func testCancellingTheSubscription_hidesTheOlderPathsAgain() throws {
        let app = launchSignedIn()
        openSubscriptionFromAccount(app)
        let subscribe = app.buttons["subscriptionPurchaseButton"]
        let restore = app.buttons["subscriptionRestoreButton"]
        let cancel = app.buttons["subscriptionCancelButton"]
        let active = app.descendants(matching: .any)["subscriptionActiveState"]
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10))
        XCTAssertTrue(restore.exists)
        XCTAssertFalse(cancel.exists)
        subscribe.tap()
        let purchase = app.alerts["Test subscription"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 10))
        purchase.buttons["Continue"].tap()
        XCTAssertTrue(active.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        XCTAssertFalse(restore.exists)

        // Pro shows all 15 sample paths.
        app.buttons["subscriptionCloseButton"].tap()
        tabButton("Main", in: app).tap()
        openHistory(app)
        let rows = app.buttons.matching(identifier: "historyRow")
        XCTAssertTrue(waitForCount(15, of: rows), "\(rows.count)")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)).tap()
        XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 10))

        openSubscriptionFromAccount(app)
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        let alert = app.alerts["Cancel subscription?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        attachScreenshot("subscription-cancel-alert")
        alert.buttons["Keep Pro"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        XCTAssertTrue(active.exists)
        XCTAssertTrue(cancel.exists)
        XCTAssertFalse(subscribe.exists)

        cancel.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["Cancel subscription"].tap()
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(restore.exists)
        XCTAssertFalse(cancel.exists)
        XCTAssertFalse(active.exists)
        attachScreenshot("subscription-cancelled")

        app.buttons["subscriptionCloseButton"].tap()
        XCTAssertTrue(subscribe.waitForNonExistence(timeout: 10))
        tabButton("Main", in: app).tap()
        openHistory(app)
        XCTAssertTrue(waitForCount(10, of: rows), "\(rows.count)")
        XCTAssertTrue(app.staticTexts["historyHiddenMessage"].exists)
        XCTAssertTrue(app.buttons["historyProButton"].exists)
    }

    @MainActor
    private func openSubscriptionFromAccount(_ app: XCUIApplication) {
        tabButton("Account", in: app).tap()
        let card = app.buttons["accountPremiumCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        for _ in 0..<3 where !card.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        card.tap()
        XCTAssertTrue(app.descendants(matching: .any)["subscriptionScreen"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testDeletion_cancelConfirmAndDontAskAgain() throws {
        let app = launchSignedIn()
        openHistory(app)
        let rows = app.buttons.matching(identifier: "historyRow")
        let popup = app.descendants(matching: .any)["historyDeletePopup"]
        let first = rows.element(boundBy: 0).label
        let second = rows.element(boundBy: 1).label
        let third = rows.element(boundBy: 2).label

        swipeDelete(app)
        XCTAssertTrue(popup.waitForExistence(timeout: 10))
        attachScreenshot("history-delete-popup")
        app.buttons["historyDeleteCancel"].tap()
        XCTAssertTrue(app.buttons["historyDeleteCancel"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(rows.element(boundBy: 0).waitForExistence(timeout: 10))
        XCTAssertEqual(rows.element(boundBy: 0).label, first)
        XCTAssertEqual(rows.count, 10)

        swipeDelete(app)
        XCTAssertTrue(popup.waitForExistence(timeout: 10))
        let checkbox = app.switches["historyDontAskAgainCheckbox"]
        XCTAssertEqual(checkbox.value as? String, "0")
        checkbox.tap()
        XCTAssertEqual(checkbox.value as? String, "1")
        app.buttons["historyDeleteConfirm"].tap()
        XCTAssertTrue(app.buttons["historyDeleteConfirm"].waitForNonExistence(timeout: 10))
        // A hidden path takes the free place, so 10 rows stay.
        XCTAssertTrue(waitForLabel(second, of: rows.element(boundBy: 0)), rows.element(boundBy: 0).label)
        XCTAssertTrue(waitForCount(10, of: rows), "\(rows.count)")

        swipeDelete(app)
        XCTAssertTrue(waitForLabel(third, of: rows.element(boundBy: 0)), rows.element(boundBy: 0).label)
        XCTAssertTrue(waitForCount(10, of: rows), "\(rows.count)")
        XCTAssertFalse(app.buttons["historyDeleteConfirm"].exists)
    }

    @MainActor
    func testDeleteSavedPathsOnAccount_emptiesTheHistory() throws {
        let app = launchSignedIn()
        tabButton("Account", in: app).tap()
        let delete = app.buttons["accountDeleteHistoryButton"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        for _ in 0..<3 where !delete.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(delete.isEnabled)

        delete.tap()
        let alert = app.alerts["Delete saved paths?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts[
            "15 saved paths will be deleted from your account. This cannot be undone."
        ].exists)
        alert.buttons["Delete saved paths"].tap()

        let disabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false"), object: delete
        )
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 10), .completed)
        attachScreenshot("account-history-deleted")

        tabButton("Main", in: app).tap()
        let history = app.buttons["historyPicker"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        let empty = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false AND value == 'No saved paths yet'"),
            object: history
        )
        XCTAssertEqual(XCTWaiter.wait(for: [empty], timeout: 10), .completed)
    }

    @MainActor
    func testFitRouteButton_isShownOnlyWithAPath() throws {
        let app = launchSignedIn()
        let fit = app.buttons["fitRouteButton"]
        XCTAssertTrue(app.buttons["locateMeButton"].isHittable)
        XCTAssertFalse(fit.exists)

        openHistory(app)
        app.buttons.matching(identifier: "historyRow").element(boundBy: 0).tap()

        XCTAssertTrue(fit.waitForExistence(timeout: 10))
        XCTAssertEqual(fit.label, "Show the whole path")
        XCTAssertTrue(fit.isHittable)
        fit.tap()
        XCTAssertTrue(fit.isHittable)
        attachScreenshot("fit-route-portrait")

        app.buttons["clearRouteButton"].tap()
        XCTAssertTrue(fit.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testMapButtons_inLandscape_doNotOverlapThePanelOrTopBar() throws {
        let app = launchSignedIn()
        openHistory(app)
        // Modes cycle in the sample, so the third path is public transport.
        app.buttons.matching(identifier: "historyRow").element(boundBy: 2).tap()
        let attribution = app.descendants(matching: .any)
            .matching(identifier: "transitAttributionLink").firstMatch
        XCTAssertTrue(attribution.waitForExistence(timeout: 10))
        let panel = app.descendants(matching: .any).matching(identifier: "routePanel").firstMatch
        let portraitWidth = panel.frame.width
        // The content area is the window without a side tab column.
        let contentWidth = app.windows.firstMatch.frame.width - sideTabColumnWidth(in: app)
        XCTAssertGreaterThan(portraitWidth, contentWidth - 40, "\(panel.frame), content \(contentWidth)")

        // `tearDown` restores portrait, also after a failure.
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > window.frame.height }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 10), .completed)
        attachScreenshot("fit-route-landscape")

        let buttons = ["locateMeButton", "fitRouteButton", "offlineMapsButton"].map { app.buttons[$0] }
        // The panel is docked at the leading side, so the map stays visible.
        // The top bar pickers span the content area, which a side tab column narrows.
        let contentMidX = (app.buttons["transportPicker"].frame.minX + app.buttons["historyPicker"].frame.maxX) / 2
        XCTAssertLessThanOrEqual(
            panel.frame.maxX, contentMidX + 8, "panel \(panel.frame), content middle \(contentMidX)"
        )
        let clear = app.buttons["clearRouteButton"]
        XCTAssertTrue(clear.isHittable, "\(clear.frame)")
        let obstacles = [
            panel,
            attribution,
            app.buttons["transportPicker"],
            app.buttons["historyPicker"],
        ]
        for obstacle in obstacles {
            XCTAssertTrue(obstacle.exists, obstacle.debugDescription)
        }
        for (index, button) in buttons.enumerated() {
            XCTAssertTrue(button.isHittable, button.debugDescription)
            XCTAssertTrue(window.frame.contains(button.frame), "\(button.frame)")
            for other in obstacles + Array(buttons.dropFirst(index + 1)) {
                XCTAssertFalse(
                    button.frame.intersects(other.frame),
                    "\(button.identifier) \(button.frame) overlaps \(other.identifier) \(other.frame)"
                )
            }
        }

        XCUIDevice.shared.orientation = .portrait
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                window.frame.height > window.frame.width && abs(panel.frame.width - portraitWidth) < 1
            },
            object: nil
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [restored], timeout: 10), .completed,
            "panel \(panel.frame), was \(portraitWidth) wide"
        )
    }

    @MainActor
    func testOffer_savePaths_removesTheOfferAndFillsTheHistory() throws {
        let app = launchUndecided()
        buildRoute(app)
        let accept = app.buttons["historyOfferAccept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(accept.isHittable)
        XCTAssertTrue(app.staticTexts["Save your paths to your account?"].exists)
        attachScreenshot("history-offer")

        accept.tap()

        XCTAssertTrue(accept.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["historyOfferDecline"].exists)
        XCTAssertTrue(waitUntilEnabled(app.buttons["historyPicker"]))
        openHistory(app)
        XCTAssertTrue(waitForCount(1, of: app.buttons.matching(identifier: "historyRow")))
        attachScreenshot("history-offer-accepted")
    }

    @MainActor
    func testOffer_notNow_isNotAskedAgainForTheNextRoute() throws {
        let app = launchUndecided()
        buildRoute(app)
        let decline = app.buttons["historyOfferDecline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 10), app.debugDescription)

        decline.tap()

        XCTAssertTrue(decline.waitForNonExistence(timeout: 10))
        app.buttons["clearRouteButton"].tap()
        XCTAssertTrue(app.buttons["clearRouteButton"].waitForNonExistence(timeout: 10))
        buildRoute(app)
        XCTAssertFalse(app.buttons["historyOfferAccept"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["historyPicker"].isEnabled)
    }

    @MainActor
    func testSwitchTurnedOnInAccount_savesTheRouteOnTheMap() throws {
        let app = launchUndecided()
        buildRoute(app)
        XCTAssertTrue(app.buttons["historyOfferAccept"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["historyPicker"].isEnabled)

        tabButton("Account", in: app).tap()
        let toggle = app.switches["accountHistoryToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        // The row is wider than the control, so its trailing end is tapped.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 10), .completed)
        tabButton("Main", in: app).tap()

        XCTAssertTrue(waitUntilEnabled(app.buttons["historyPicker"]))
        XCTAssertFalse(app.buttons["historyOfferAccept"].exists)
        openHistory(app)
        XCTAssertTrue(waitForCount(1, of: app.buttons.matching(identifier: "historyRow")))
    }

    /// Signed in with an empty history and saving never chosen.
    @MainActor
    private func launchUndecided() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices", "-useSampleHistory", "-undecidedHistory"]
        app.launch()
        let history = app.buttons["historyPicker"]
        XCTAssertTrue(history.waitForExistence(timeout: 30))
        XCTAssertFalse(history.isEnabled)
        return app
    }

    /// A long press on the placeholder map asks for the fake route.
    @MainActor
    private func buildRoute(_ app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["clearRouteButton"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["fitRouteButton"].waitForExistence(timeout: 10), app.debugDescription)
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"), object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }

    /// The sample user is signed in, so the app opens on the main tab.
    @MainActor
    private func launchSignedIn() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-useInertServices", "-useSampleHistory"]
        app.launch()
        let history = app.buttons["historyPicker"]
        XCTAssertTrue(history.waitForExistence(timeout: 30))
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"), object: history
        )
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        return app
    }

    @MainActor
    @discardableResult
    private func openHistory(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["historyPicker"].tap()
        let list = app.descendants(matching: .any).matching(identifier: "historyList").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), app.debugDescription)
        return list
    }

    /// Swipes the first row and taps the revealed button.
    @MainActor
    private func swipeDelete(_ app: XCUIApplication) {
        app.buttons.matching(identifier: "historyRow").element(boundBy: 0).swipeLeft()
        // The row's identifier replaces "historyDeleteButton", so it is found by label.
        let delete = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10), app.debugDescription)
        delete.tap()
    }

    @MainActor
    private func waitForCount(_ count: Int, of query: XCUIElementQuery) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "count == %d", count), object: query
        )
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }

    @MainActor
    private func waitForLabel(_ label: String, of element: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label), object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        // Lets the animation finish.
        _ = XCUIApplication().wait(for: .notRunning, timeout: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
