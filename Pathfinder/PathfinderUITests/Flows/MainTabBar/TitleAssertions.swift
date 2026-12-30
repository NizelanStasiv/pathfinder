import XCTest

extension XCTestCase {
    /// The title must be one element for VoiceOver. The system `.inlineLarge`
    /// title has no header trait, which is an accepted system limitation.
    @MainActor
    func assertTitleExposedOnce(
        _ title: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let texts = app.staticTexts.matching(NSPredicate(format: "label == %@", title))
        XCTAssertTrue(texts.firstMatch.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
        XCTAssertEqual(texts.count, 1, app.debugDescription, file: file, line: line)
    }
}
