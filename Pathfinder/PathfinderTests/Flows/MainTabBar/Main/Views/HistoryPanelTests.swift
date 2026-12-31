import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class HistoryPanelTests: XCTestCase {

    private var hosted: HostedView?
    private let maxHeight: CGFloat = 300

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    private func host(_ count: Int, hasError: Bool = false, hiddenBeyond: Int? = nil) throws -> HostedView {
        hosted?.tearDown()
        let hosted = try HostedView(HistoryPanel(
            entries: RouteHistoryEntry.stubs(count), hasError: hasError, isRetrying: false,
            maxHeight: maxHeight, onSelect: { _ in }, onDelete: { _ in }, onReachEnd: {}, onRetry: {},
            hiddenBeyond: hiddenBeyond
        ))
        self.hosted = hosted
        return hosted
    }

    private func listHeights(_ hosted: HostedView) async -> (visible: CGFloat, content: CGFloat) {
        let laidOut = await hosted.waitUntil {
            guard let list = hosted.scrollViewHeights.first else { return false }
            return list.content > 0 && abs(list.visible - min(list.content, self.maxHeight)) < 60
        }
        XCTAssertTrue(laidOut, "\(hosted.scrollViewHeights)")
        return hosted.scrollViewHeights.first ?? (0, 0)
    }

    func testShortList_isAsTallAsItsRows() async throws {
        let heights = await listHeights(try host(2))

        XCTAssertLessThan(heights.visible, maxHeight)
        XCTAssertEqual(heights.visible, heights.content, accuracy: 1)
        XCTAssertGreaterThanOrEqual(heights.visible, 88)
    }

    func testLongList_stopsAtTheLimitAndScrolls() async throws {
        let heights = await listHeights(try host(20))

        XCTAssertEqual(heights.visible, maxHeight, accuracy: 1)
        XCTAssertGreaterThan(heights.content, maxHeight)
    }

    func testErrorBanner_takesItsShareOfTheLimit() async throws {
        let hosted = try host(20, hasError: true)
        let shrunk = await hosted.waitUntil {
            guard let height = hosted.scrollViewHeights.first?.visible else { return false }
            return height > 0 && height < self.maxHeight - 44
        }

        XCTAssertTrue(shrunk, "\(hosted.scrollViewHeights)")
        XCTAssertTrue(hosted.recognizedText().contains("Retry"), hosted.recognizedText())
    }

    /// The row has a swipe action and an accessibility action, both "Delete".
    /// VoiceOver should offer it once.
    func testRow_offersDeleteToVoiceOverOnce() async throws {
        let hosted = try host(2)
        _ = await listHeights(hosted)
        _ = await hosted.waitUntil(timeout: 3) { !hosted.accessibilityActionNames.isEmpty }
        let actions = hosted.accessibilityActionNames
        try XCTSkipIf(actions.isEmpty, "No accessibility elements in this unit test host")

        XCTAssertEqual(actions.count, 2, "One element with actions per row: \(actions)")
        for names in actions {
            XCTAssertEqual(names.filter { $0 == "Delete" }.count, 1, "\(actions)")
        }
    }

    // MARK: - Hidden paths

    /// The text on screen once it contains `expected`, with line breaks as spaces.
    private func text(of hosted: HostedView, containing expected: String) async -> String {
        func read() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }
        let shown = await hosted.waitUntil { read().contains(expected) }
        XCTAssertTrue(shown, read())
        return read()
    }

    func testHiddenFooter_belowTheFreeLimit_offersPro() async throws {
        let hosted = try host(2, hiddenBeyond: PremiumStatus.freeHistoryLimit)

        let text = await text(of: hosted, containing: "See Pathfinder Pro")

        XCTAssertTrue(text.contains("Older paths are hidden"), text)
        XCTAssertTrue(text.contains("shows up to 100"), text)
    }

    func testHiddenFooter_atTheProLimit_isTextOnly() async throws {
        let hosted = try host(2, hiddenBeyond: PremiumStatus.proHistoryLimit)

        let text = await text(of: hosted, containing: "Only the newest 100 paths are shown")

        XCTAssertFalse(text.contains("See Pathfinder Pro"), text)
        XCTAssertFalse(text.contains("Older paths are hidden"), text)
    }

    func testWithoutHiddenPaths_thereIsNoFooter() async throws {
        let hosted = try host(2)
        _ = await listHeights(hosted)

        // The rows are read, so a footer would be too.
        let text = await text(of: hosted, containing: "About 10")

        XCTAssertFalse(text.contains("Pathfinder Pro"), text)
        XCTAssertFalse(text.contains("Older paths"), text)
        XCTAssertFalse(text.contains("Only the newest"), text)
    }
}
