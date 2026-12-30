import XCTest
@testable import Pathfinder

@MainActor
final class OfflineMapsViewModelTests: XCTestCase {

    private var provider: FakeOfflineMapProvider!
    private var keepAlive: FakeDownloadKeepAlive!
    private var viewModel: OfflineMapsViewModel!

    override func setUp() async throws {
        provider = FakeOfflineMapProvider()
        keepAlive = FakeDownloadKeepAlive()
        viewModel = OfflineMapsViewModel(provider: provider, keepAlive: keepAlive)
    }

    private func assertEventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func startDownload() async {
        let expected = provider.downloads.count + 1
        viewModel.select(.box())
        viewModel.download()
        await assertEventually { self.provider.downloads.count == expected }
    }

    func testSelect_validArea_canDownload() {
        viewModel.select(.box())

        XCTAssertTrue(viewModel.canDownload)
        XCTAssertNil(viewModel.areaProblem)
        XCTAssertNotNil(viewModel.estimatedArea)
    }

    func testDownload_withUnusableArea_isIgnoredAndExplained() {
        let cases: [(OfflineMapBounds?, OfflineMapError)] = [
            (nil, .invalidBounds),
            (.box(south: 51), .invalidBounds),
            (.box(south: 0, west: 0, north: 1, east: 1), .regionTooLarge)
        ]
        for (bounds, error) in cases {
            viewModel.select(bounds)
            viewModel.download()

            XCTAssertFalse(viewModel.canDownload)
            XCTAssertFalse(viewModel.isDownloading)
            XCTAssertEqual(viewModel.areaProblem, error.message)
            XCTAssertEqual(viewModel.estimatedArea == nil, error == .invalidBounds)
        }
        XCTAssertTrue(provider.downloads.isEmpty)
    }

    func testDownload_reportsProgressThenReloadsAndClearsName() async {
        viewModel.name = "  Kyiv  "
        await startDownload()
        XCTAssertEqual(provider.downloads[0].name, "Kyiv")
        XCTAssertEqual(viewModel.downloadProgress, 0)
        XCTAssertFalse(viewModel.canDownload)

        provider.downloads[0].continuation.yield(0.5)
        await assertEventually { self.viewModel.downloadProgress == 0.5 }

        provider.storedRegions = [.stub("new")]
        provider.downloads[0].continuation.finish()

        await assertEventually { self.viewModel.regions.map(\.id) == ["new"] }
        XCTAssertNil(viewModel.downloadProgress)
        XCTAssertEqual(viewModel.name, "")
        XCTAssertNil(viewModel.errorMessage)
    }

    func testDownload_blankName_usesNumberedDefault() async {
        provider.storedRegions = [.stub("Map area 1"), .stub("Map area 3")]
        await viewModel.load()
        viewModel.name = "   "

        await startDownload()

        XCTAssertEqual(provider.downloads[0].name, "Map area 2")
    }

    func testDownload_whileRunning_secondCallIsIgnored() async {
        await startDownload()

        viewModel.download()

        XCTAssertEqual(provider.downloads.count, 1)
    }

    func testDownload_failure_showsMessageAndRetryClearsIt() async {
        await startDownload()

        provider.downloads[0].continuation.finish(throwing: OfflineMapError.storage)

        await assertEventually { self.viewModel.errorMessage != nil }
        XCTAssertEqual(viewModel.errorMessage, OfflineMapError.storage.message)
        XCTAssertNil(viewModel.downloadProgress)
        XCTAssertTrue(viewModel.canDownload)

        viewModel.download()
        XCTAssertNil(viewModel.errorMessage)
    }

    func testCancel_stopsStreamWithoutErrorAndAllowsNewDownload() async {
        await startDownload()

        viewModel.cancelDownload()

        XCTAssertNil(viewModel.downloadProgress)
        await assertEventually { self.provider.downloads[0].cancellations.count == 1 }
        await startDownload()
        provider.downloads[0].continuation.yield(0.9)
        provider.downloads[0].continuation.finish(throwing: OfflineMapError.network)
        provider.downloads[1].continuation.yield(0.2)
        await assertEventually { self.viewModel.downloadProgress == 0.2 }
        XCTAssertNil(viewModel.errorMessage)
    }

    func testDownload_survivesReselect() async {
        await startDownload()
        provider.downloads[0].continuation.yield(0.4)
        await assertEventually { self.viewModel.downloadProgress == 0.4 }

        viewModel.select(nil)
        viewModel.select(.box(south: 40, north: 40.1))

        XCTAssertEqual(viewModel.downloadProgress, 0.4)
        XCTAssertEqual(provider.downloads[0].cancellations.count, 0)
    }

    func testDeinit_cancelsDownload() async {
        await startDownload()
        let cancellations = provider.downloads[0].cancellations

        viewModel = nil

        await assertEventually { cancellations.count == 1 }
    }

    func testDelete_removesAndReloads() async {
        provider.storedRegions = [.stub("a"), .stub("b")]
        await viewModel.load()

        await viewModel.delete(.stub("a"))

        XCTAssertEqual(provider.removed, ["a"])
        XCTAssertEqual(viewModel.regions.map(\.id), ["b"])
        XCTAssertNil(viewModel.errorMessage)
    }

    func testDelete_failure_keepsMessageAfterReload() async {
        provider.storedRegions = [.stub("a")]
        provider.removeError = OfflineMapError.storage

        await viewModel.delete(.stub("a"))

        XCTAssertEqual(viewModel.errorMessage, OfflineMapError.storage.deletionMessage)
        XCTAssertEqual(viewModel.regions.map(\.id), ["a"])
    }

    func testLoad_failure_showsMessage() async {
        provider.regionsError = URLError(.timedOut)

        await viewModel.load()

        XCTAssertEqual(viewModel.listErrorMessage, OfflineMapError.network.listMessage)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.regions.isEmpty)
    }

    func testLoad_olderResultFinishingLast_isDropped() async {
        provider.holdsRegions = true
        let viewModel: OfflineMapsViewModel = viewModel
        let first = Task { await viewModel.load() }
        await assertEventually { self.provider.regionRequests == 1 }
        let second = Task { await viewModel.load() }
        await assertEventually { self.provider.regionRequests == 2 }

        provider.answerRegions(1, with: [.stub("newer")])
        await second.value
        provider.answerRegions(0, with: [.stub("stale")])
        await first.value

        XCTAssertEqual(viewModel.regions.map(\.id), ["newer"])
    }

    private func failDownload(_ index: Int, with error: OfflineMapError) async {
        provider.downloads[index].continuation.finish(throwing: error)
        await assertEventually { !self.viewModel.isDownloading }
    }

    private func assertKeepAlive(_ begins: Int, _ ends: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(keepAlive.begins, begins, "begins", file: file, line: line)
        XCTAssertEqual(keepAlive.ends, ends, "ends", file: file, line: line)
    }

    func testKeepAlive_isBalancedOnSuccess() async {
        await startDownload()
        assertKeepAlive(1, 0)

        provider.downloads[0].continuation.finish()
        await assertEventually { !self.viewModel.isDownloading }

        assertKeepAlive(1, 1)
    }

    func testKeepAlive_isBalancedOnFailure() async {
        await startDownload()

        await failDownload(0, with: .network)

        assertKeepAlive(1, 1)
    }

    func testKeepAlive_isBalancedOnCancelThenRestart() async {
        await startDownload()
        viewModel.cancelDownload()
        assertKeepAlive(1, 1)

        await startDownload()
        assertKeepAlive(2, 1)
        // The cancelled download has nothing left to release.
        provider.downloads[0].continuation.finish(throwing: OfflineMapError.network)
        provider.downloads[1].continuation.finish()
        await assertEventually { !self.viewModel.isDownloading }

        assertKeepAlive(2, 2)
    }

    func testKeepAlive_isReleasedOnDeinit() async {
        await startDownload()

        viewModel = nil

        await assertEventually { self.keepAlive.ends == 1 }
        assertKeepAlive(1, 1)
    }

    func testKeepAlive_isUntouchedWithoutDownload() {
        viewModel.cancelDownload()
        viewModel.download()
        viewModel = nil

        assertKeepAlive(0, 0)
    }

    func testCancelDownload_withoutDownload_changesNothing() async {
        viewModel.cancelDownload()

        XCTAssertNil(viewModel.downloadProgress)
        XCTAssertNil(viewModel.errorMessage)
        await startDownload()
        provider.downloads[0].continuation.yield(0.3)
        await assertEventually { self.viewModel.downloadProgress == 0.3 }
    }

    func testUnseenFailure_withClosedSheet_isFlaggedAndClearedOnOpen() async {
        viewModel.sheetOpened()
        await startDownload()
        viewModel.sheetClosed()

        await failDownload(0, with: .network)

        XCTAssertTrue(viewModel.hasUnseenDownloadFailure)
        viewModel.sheetOpened()
        XCTAssertFalse(viewModel.hasUnseenDownloadFailure)
        XCTAssertEqual(viewModel.errorMessage, OfflineMapError.network.message)
    }

    func testFailure_withOpenSheet_isNotUnseen() async {
        viewModel.sheetOpened()
        await startDownload()

        await failDownload(0, with: .network)

        XCTAssertFalse(viewModel.hasUnseenDownloadFailure)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testUnseenFailure_isClearedByNewDownload() async {
        await startDownload()
        await failDownload(0, with: .storage)
        XCTAssertTrue(viewModel.hasUnseenDownloadFailure)

        await startDownload()

        XCTAssertFalse(viewModel.hasUnseenDownloadFailure)
    }

    func testCancelledError_isNotFlagged() async {
        await startDownload()

        await failDownload(0, with: .cancelled)

        XCTAssertFalse(viewModel.hasUnseenDownloadFailure)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testSheetClosed_dropsShownErrors() async {
        provider.regionsError = OfflineMapError.storage
        provider.removeError = OfflineMapError.storage
        await viewModel.delete(.stub("a"))
        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertNotNil(viewModel.listErrorMessage)

        viewModel.sheetClosed()

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.listErrorMessage)
    }

    func testListError_isClearedBySuccessfulLoad() async {
        provider.regionsError = OfflineMapError.unknown
        await viewModel.load()
        XCTAssertNotNil(viewModel.listErrorMessage)

        provider.regionsError = nil
        provider.storedRegions = [.stub("a")]
        await viewModel.load()

        XCTAssertNil(viewModel.listErrorMessage)
        XCTAssertEqual(viewModel.regions.map(\.id), ["a"])
    }
}
