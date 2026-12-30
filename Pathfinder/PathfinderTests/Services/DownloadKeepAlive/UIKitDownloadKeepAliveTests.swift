import UIKit
import XCTest
@testable import Pathfinder

/// Changes only the idle timer flag of the test host, and restores it.
@MainActor
final class UIKitDownloadKeepAliveTests: XCTestCase {

    private var wasDisabled = false

    override func setUp() async throws {
        wasDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = false
    }

    override func tearDown() async throws {
        UIApplication.shared.isIdleTimerDisabled = wasDisabled
    }

    func testHolders_onlyTheLastEndReleasesTheScreen() {
        let keepAlive = UIKitDownloadKeepAlive()

        keepAlive.begin()
        keepAlive.begin()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        keepAlive.end()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled, "One holder is left")

        keepAlive.end()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testExtraEnd_isHarmless() {
        let keepAlive = UIKitDownloadKeepAlive()
        keepAlive.begin()
        keepAlive.end()

        keepAlive.end()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)

        // The extra call must not leave a negative count behind.
        keepAlive.begin()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        keepAlive.end()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testEnd_withoutBegin_leavesOtherOwnersAlone() {
        UIApplication.shared.isIdleTimerDisabled = true

        UIKitDownloadKeepAlive().end()

        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
    }
}
