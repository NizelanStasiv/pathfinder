import XCTest

/// The tab titles and their symbols, as in `MainTab`.
private let tabSymbols = ["Main": "house", "Account": "person.crop.circle", "Settings": "gearshape"]

extension XCTestCase {
    /// The tabs are a tab bar, or, on some screen shapes, a column at the side
    /// that is exposed as a toolbar.
    @MainActor
    func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let bar = app.tabBars.buttons[title]
        let side = sideTabButton(title, in: app)
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in bar.exists || side.exists }, object: nil
        )
        // A missing tab is reported by the caller, on the tab bar button.
        _ = XCTWaiter.wait(for: [shown], timeout: 10)
        return side.exists ? side : bar
    }

    @MainActor
    func assertNoTabs(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            app.tabBars.firstMatch.waitForNonExistence(timeout: 10), app.debugDescription, file: file, line: line
        )
        for title in tabSymbols.keys {
            XCTAssertTrue(
                sideTabButton(title, in: app).waitForNonExistence(timeout: 10),
                app.debugDescription, file: file, line: line
            )
        }
    }

    /// The width that a side tab column takes from the content, or zero.
    @MainActor
    func sideTabColumnWidth(in app: XCUIApplication) -> CGFloat {
        let first = sideTabButton("Main", in: app)
        let second = sideTabButton("Account", in: app)
        // Buttons in one row are a bottom bar, which takes no width.
        guard first.exists, second.exists, abs(first.frame.midX - second.frame.midX) < 1 else { return 0 }
        let window = app.windows.firstMatch.frame
        return min(window.maxX - first.frame.minX, first.frame.maxX - window.minX)
    }

    /// The symbol keeps other controls named like a tab out of the match.
    /// No `firstMatch`: it would search only the first toolbar, which holds the
    /// content, and never find the tabs.
    @MainActor
    private func sideTabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        guard let symbol = tabSymbols[title] else {
            preconditionFailure("No tab is titled \(title)")
        }
        return app.toolbars.buttons
            .matching(NSPredicate(format: "label == %@ AND identifier == %@", title, symbol))
            .element
    }
}
