import CoreGraphics
import XCTest
@testable import Pathfinder

@MainActor
final class MainOverlayLayoutTests: XCTestCase {

    private func layout(_ width: CGFloat, _ height: CGFloat, compact: Bool = false) -> MainOverlayLayout {
        MainOverlayLayout(containerSize: CGSize(width: width, height: height), isVerticallyCompact: compact)
    }

    /// The horizontal padding of the overlays.
    private let padding: CGFloat = 12

    func testUnfoldedDuo_docksThePanelInTheLeadingHalf() {
        let layout = layout(870, 672)

        XCTAssertTrue(layout.isPanelDocked)
        XCTAssertEqual(layout.dockedPanelWidth, 380)
        // 478 is the middle of the unfolded window.
        XCTAssertLessThan(padding + layout.dockedPanelWidth, 478)
    }

    func testUnfoldedDuo_startsTheHistoryAfterThePanel() {
        let layout = layout(870, 672)

        XCTAssertEqual(layout.historyMaxWidth, 360)
        XCTAssertGreaterThan(870 - padding - layout.historyMaxWidth, padding + layout.dockedPanelWidth)
    }

    func testUnfoldedDuo_givesTheHistoryAndPanelMoreHeight() {
        let layout = layout(870, 672)

        XCTAssertEqual(layout.historyMaxHeight, 672 * 0.7, accuracy: 0.001)
        XCTAssertEqual(layout.panelHeightLimit(topHeight: 60), 672 - 60 - 16)
    }

    func testFoldedDuo_keepsTheBottomLayout() {
        assertBottomLayout(392, 696)
    }

    func testPortraitIPhone_keepsTheBottomLayout() {
        assertBottomLayout(402, 778)
    }

    func testPortraitIPad_keepsTheBottomLayout() {
        assertBottomLayout(820, 1180)
    }

    func testLandscapeIPhone_docksThePanelAndKeepsTheHistoryLimits() {
        let layout = layout(750, 381, compact: true)

        XCTAssertTrue(layout.isPanelDocked)
        XCTAssertEqual(layout.historyMaxWidth, 560)
        XCTAssertEqual(layout.historyMaxHeight, 381 * 0.5, accuracy: 0.001)
        XCTAssertEqual(layout.panelHeightLimit(topHeight: 50), 381 - 50 - 16)
    }

    func testVerticallyCompactWindow_countsAsShortWhateverItsHeight() {
        let layout = layout(870, 672, compact: true)

        XCTAssertTrue(layout.isPanelDocked)
        XCTAssertEqual(layout.historyMaxWidth, 560)
        XCTAssertEqual(layout.historyMaxHeight, 672 * 0.5, accuracy: 0.001)
    }

    func testHeightBelow450_isShort() {
        XCTAssertTrue(layout(400, 449).isPanelDocked)
        XCTAssertFalse(layout(400, 450).isPanelDocked)
    }

    func testDockedPanelWidth_isAShareOfTheWidthUpTo380() {
        XCTAssertEqual(layout(700, 600).dockedPanelWidth, 315, accuracy: 0.001)
        XCTAssertEqual(layout(844, 390).dockedPanelWidth, 379.8, accuracy: 0.001)
        XCTAssertEqual(layout(1400, 900).dockedPanelWidth, 380)
    }

    func testDockedPanelWidth_inANarrowWindow_keepsAReadableMinimum() {
        XCTAssertEqual(layout(400, 300).dockedPanelWidth, 260)
    }

    func testDockedPanelWidth_inAVeryNarrowWindow_leavesRoomForTheControls() {
        // 300 less the padding on both sides, the buttons and their spacing.
        XCTAssertEqual(layout(300, 300).dockedPanelWidth, 300 - 24 - MapControlButtons.buttonSize - 8)
        XCTAssertEqual(layout(50, 300).dockedPanelWidth, 22.5, accuracy: 0.001)
    }

    func testWideWindowsFrom700To743_keepTheHistoryInTheTrailingHalf() {
        for width: CGFloat in [700, 720, 743] {
            let layout = layout(width, 600)

            XCTAssertTrue(layout.isPanelDocked, "width \(width)")
            XCTAssertEqual(layout.historyMaxWidth, width / 2 - padding, "width \(width)")
            XCTAssertGreaterThanOrEqual(width - padding - layout.historyMaxWidth, width / 2, "width \(width)")
            XCTAssertLessThan(padding + layout.dockedPanelWidth, width / 2, "width \(width)")
        }
    }

    func testZeroSize_isNotDocked() {
        XCTAssertFalse(layout(0, 0).isPanelDocked)
        XCTAssertFalse(layout(0, 0, compact: true).isPanelDocked)
    }

    private func assertBottomLayout(
        _ width: CGFloat,
        _ height: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let layout = layout(width, height)

        XCTAssertFalse(layout.isPanelDocked, file: file, line: line)
        XCTAssertEqual(layout.historyMaxWidth, 560, file: file, line: line)
        XCTAssertEqual(layout.historyMaxHeight, height * 0.5, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(
            layout.panelHeightLimit(topHeight: 60), height * 0.45,
            accuracy: 0.001, file: file, line: line
        )
    }
}
