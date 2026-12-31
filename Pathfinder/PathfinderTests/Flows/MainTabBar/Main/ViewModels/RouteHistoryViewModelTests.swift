import XCTest
@testable import Pathfinder

@MainActor
final class RouteHistoryViewModelTests: XCTestCase {

    private var store: FakeRouteHistoryStore!
    private var userID: String?
    /// The visible limit of each user, none for a user without an entry.
    private var limits: [String: Int] = [:]
    private var preferences: RouteHistoryPreferences!
    private var viewModel: RouteHistoryViewModel!
    private var observations: [Task<Void, Never>] = []

    override func setUp() async throws {
        store = FakeRouteHistoryStore()
        userID = "user-1"
        limits = [:]
        preferences = RouteHistoryPreferences()
        viewModel = makeViewModel()
    }

    override func tearDown() async throws {
        observations.forEach { $0.cancel() }
        observations = []
    }

    private func makeViewModel() -> RouteHistoryViewModel {
        RouteHistoryViewModel(
            store: store,
            currentUserID: { [unowned self] in self.userID },
            preferences: preferences,
            visibleLimit: { [unowned self] in self.limits[$0] }
        )
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    /// Does what `.task(id: streamID)` does: cancels the last observation and
    /// starts a new one.
    private func observe(cancellingPrevious: Bool = true) async {
        if cancellingPrevious { observations.last?.cancel() }
        let count = store.listeners.count
        let viewModel: RouteHistoryViewModel = viewModel
        observations.append(Task { await viewModel.observe() })
        await wait { self.store.listeners.count == count + 1 }
    }

    private func show(_ count: Int, hasMore: Bool = false) async {
        await observe()
        let entries = RouteHistoryEntry.stubs(count)
        store.send(entries, hasMore: hasMore, to: store.listeners.count - 1)
        await wait { self.viewModel.entries == entries }
    }

    // MARK: - Availability and streaming

    func testGuest_listensToNothingAndCannotOpen() async {
        userID = nil
        viewModel = makeViewModel()

        await viewModel.observe()
        viewModel.togglePanel()

        XCTAssertEqual(viewModel.availability, .guest)
        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(store.listeners.count, 0)
    }

    func testSignedIn_isEmptyUntilAPageArrivesThenFollowsTheStream() async {
        await observe()
        XCTAssertEqual(viewModel.availability, .empty)
        viewModel.togglePanel()
        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(store.listeners[0].userID, "user-1")
        XCTAssertEqual(store.listeners[0].limit, RouteHistoryViewModel.pageSize)

        store.send(RouteHistoryEntry.stubs(2), to: 0)
        await wait { self.viewModel.availability == .available }
        viewModel.togglePanel()
        XCTAssertTrue(viewModel.isPresented)

        store.send(RouteHistoryEntry.stubs(3), to: 0)
        await wait { self.viewModel.entries.count == 3 }
        XCTAssertTrue(viewModel.isPresented)
        viewModel.togglePanel()
        XCTAssertFalse(viewModel.isPresented)
    }

    func testCancellingTheObservation_endsTheStream() async {
        await observe()

        observations[0].cancel()

        await wait { self.store.terminatedListeners == [0] }
        XCTAssertFalse(viewModel.hasStreamError)
    }

    func testLoadMore_raisesTheLimitOnceAndKeepsEntries() async {
        await show(30, hasMore: true)
        viewModel.togglePanel()
        let before = viewModel.streamID

        viewModel.loadMore()
        viewModel.loadMore()

        XCTAssertNotEqual(viewModel.streamID, before)
        XCTAssertEqual(viewModel.entries.count, 30)
        XCTAssertTrue(viewModel.isPresented)
        await observe()
        XCTAssertEqual(store.listeners[1].limit, 60)
        XCTAssertEqual(viewModel.entries.count, 30, "Kept until the longer page arrives")

        store.send(RouteHistoryEntry.stubs(60), hasMore: true, to: 1)
        await wait { self.viewModel.entries.count == 60 }
        viewModel.loadMore()
        await observe()
        XCTAssertEqual(store.listeners[2].limit, 90)
    }

    func testLoadMore_withoutMore_doesNothing() async {
        await show(3)
        let before = viewModel.streamID

        viewModel.loadMore()

        XCTAssertEqual(viewModel.streamID, before)
    }

    // MARK: - Errors

    func testStreamError_keepsEntriesAndRetryRecovers() async {
        await show(3, hasMore: true)
        viewModel.togglePanel()

        store.failStream(0)
        await wait { self.viewModel.hasStreamError }

        XCTAssertEqual(viewModel.entries.count, 3)
        XCTAssertTrue(viewModel.isPresented)
        let before = viewModel.streamID
        viewModel.loadMore()
        XCTAssertEqual(viewModel.streamID, before)

        viewModel.retry()
        XCTAssertTrue(viewModel.isRetrying)
        XCTAssertTrue(viewModel.hasStreamError, "Stays until a page arrives")
        let retried = viewModel.streamID
        XCTAssertNotEqual(retried, before)
        viewModel.retry()
        XCTAssertEqual(viewModel.streamID, retried)

        await observe()
        store.send(RouteHistoryEntry.stubs(4), to: 1)
        await wait { !self.viewModel.hasStreamError }
        XCTAssertFalse(viewModel.isRetrying)
        XCTAssertEqual(viewModel.entries.count, 4)
    }

    func testFailureWithoutEntries_isReachableAndCanFailAgain() async {
        await observe()

        store.failStream(0)
        await wait { self.viewModel.hasStreamError }

        XCTAssertEqual(viewModel.availability, .available)
        viewModel.togglePanel()
        XCTAssertTrue(viewModel.isPresented)
        viewModel.retry()
        await observe()
        store.failStream(1)
        await wait { !self.viewModel.isRetrying }
        XCTAssertTrue(viewModel.hasStreamError)
    }

    func testRetry_withoutError_doesNothing() {
        let before = viewModel.streamID

        viewModel.retry()

        XCTAssertEqual(viewModel.streamID, before)
        XCTAssertFalse(viewModel.isRetrying)
    }

    // MARK: - User changes

    func testUserChange_dropsEntriesAndClosesEverything() async {
        await show(30, hasMore: true)
        viewModel.togglePanel()
        await viewModel.requestDeletion(of: viewModel.entries[0])
        viewModel.loadMore()
        for next in ["user-2", nil] {
            userID = next

            viewModel.refreshUser()

            XCTAssertEqual(viewModel.userID, next)
            XCTAssertEqual(viewModel.entries, [])
            XCTAssertFalse(viewModel.isPresented)
            XCTAssertNil(viewModel.pendingDeletion)
            XCTAssertFalse(viewModel.hasStreamError)
        }
        userID = "user-2"
        await observe()
        XCTAssertEqual(store.listeners.last?.userID, "user-2")
        XCTAssertEqual(store.listeners.last?.limit, RouteHistoryViewModel.pageSize)
    }

    func testPageOrErrorOfAnEarlierUser_isIgnored() async {
        await observe()
        await observe(cancellingPrevious: false)
        userID = "user-2"
        viewModel.refreshUser()

        store.send(RouteHistoryEntry.stubs(3), to: 0)
        store.failStream(1)
        await observations[0].value
        await observations[1].value

        XCTAssertEqual(viewModel.entries, [])
        XCTAssertFalse(viewModel.hasStreamError)
    }

    func testLastEntryGone_closesThePanel() async {
        await show(1)
        viewModel.togglePanel()

        store.send([], to: 0)

        await wait { !self.viewModel.isPresented }
        XCTAssertEqual(viewModel.availability, .empty)
    }

    // MARK: - Visible limit

    /// Sends a page to the newest listener and returns once it is applied.
    private func deliver(_ count: Int, hasMore: Bool) async {
        let entries = RouteHistoryEntry.stubs(count)
        let shown = Array(entries.prefix(viewModel.visibleLimit ?? count))
        store.send(entries, hasMore: hasMore, to: store.listeners.count - 1)
        await wait { self.viewModel.entries == shown }
    }

    /// Scrolls to the end and follows with the longer page that was asked for.
    private func page(to count: Int, hasMore: Bool = true) async {
        let before = viewModel.streamID
        viewModel.loadMore()
        XCTAssertNotEqual(viewModel.streamID, before, "No further page was asked for")
        await observe()
        XCTAssertEqual(store.listeners.last?.limit, count)
        await deliver(count, hasMore: hasMore)
    }

    private func assertNoFurtherPage(file: StaticString = #filePath, line: UInt = #line) {
        let before = viewModel.streamID
        viewModel.loadMore()
        XCTAssertEqual(viewModel.streamID, before, file: file, line: line)
    }

    func testFreeLimit_showsTenAndReportsHiddenEntries() async {
        limits["user-1"] = 10
        await observe()
        XCTAssertEqual(store.listeners[0].limit, 10)

        await deliver(10, hasMore: true)

        XCTAssertEqual(viewModel.visibleLimit, 10)
        XCTAssertEqual(viewModel.entries.count, 10)
        XCTAssertTrue(viewModel.hasHiddenEntries)
        XCTAssertEqual(store.deletions, [])
        XCTAssertEqual(store.deletedUserIDs, [])
    }

    func testExactlyAsManySavedAsTheLimit_hidesNothing() async {
        limits["user-1"] = 10
        await observe()

        await deliver(10, hasMore: false)

        XCTAssertEqual(viewModel.entries.count, 10)
        XCTAssertFalse(viewModel.hasHiddenEntries)
    }

    /// A page leaves out documents it cannot read.
    func testShortPageWithOlderPaths_stillReportsHiddenEntries() async {
        limits["user-1"] = 10
        await observe()

        await deliver(9, hasMore: true)

        XCTAssertTrue(viewModel.hasHiddenEntries)
    }

    func testLoadMore_atTheLimit_doesNotRestart() async {
        limits["user-1"] = 10
        await observe()
        await deliver(10, hasMore: true)

        assertNoFurtherPage()

        XCTAssertEqual(store.listeners.count, 1)
    }

    func testProLimit_pagesUpToOneHundredAndStops() async {
        limits["user-1"] = 100
        await observe()
        XCTAssertEqual(store.listeners[0].limit, 30)
        await deliver(30, hasMore: true)
        XCTAssertFalse(viewModel.hasHiddenEntries, "Not loaded yet is not hidden")

        await page(to: 60)
        await page(to: 90)
        XCTAssertFalse(viewModel.hasHiddenEntries)
        await page(to: 100)

        XCTAssertEqual(viewModel.entries.count, 100)
        XCTAssertTrue(viewModel.hasHiddenEntries)
        assertNoFurtherPage()
    }

    func testProLimit_withExactlyOneHundredSaved_hidesNothing() async {
        limits["user-1"] = 100
        await observe()
        await deliver(30, hasMore: true)
        await page(to: 60)
        await page(to: 90)

        await page(to: 100, hasMore: false)

        XCTAssertFalse(viewModel.hasHiddenEntries)
    }

    func testUpgrade_keepsTheRowsThenLoadsMore() async {
        limits["user-1"] = 10
        await observe()
        await deliver(10, hasMore: true)
        viewModel.togglePanel()
        let before = viewModel.streamID

        limits["user-1"] = 100

        XCTAssertNotEqual(viewModel.streamID, before)
        XCTAssertEqual(viewModel.entries.count, 10)
        XCTAssertFalse(viewModel.hasHiddenEntries)
        // The longer page is not there yet, so no other one is asked for.
        assertNoFurtherPage()
        await observe()
        XCTAssertEqual(store.listeners[1].limit, 30)
        XCTAssertEqual(viewModel.entries.count, 10, "Kept until the longer page arrives")

        await deliver(30, hasMore: true)
        XCTAssertTrue(viewModel.isPresented)
        await page(to: 60)
    }

    func testDowngrade_cutsAtOnceAndKeepsHowFarWasPaged() async {
        limits["user-1"] = 100
        await observe()
        await deliver(30, hasMore: true)
        await page(to: 60)

        limits["user-1"] = 10

        XCTAssertEqual(viewModel.entries, Array(RouteHistoryEntry.stubs(60).prefix(10)))
        XCTAssertTrue(viewModel.hasHiddenEntries)
        assertNoFurtherPage()
        await observe()
        XCTAssertEqual(store.listeners.last?.limit, 10)
        await deliver(10, hasMore: true)

        limits["user-1"] = 100
        await observe()
        XCTAssertEqual(store.listeners.last?.limit, 60)
        XCTAssertEqual(store.deletions, [])
        XCTAssertEqual(store.deletedUserIDs, [])
    }

    func testUserSwitch_appliesTheLimitOfTheNewUserAndRestartsPaging() async {
        limits = ["user-1": 100, "user-2": 10]
        await observe()
        await deliver(30, hasMore: true)
        await page(to: 60)

        userID = "user-2"
        viewModel.refreshUser()

        XCTAssertEqual(viewModel.visibleLimit, 10)
        XCTAssertEqual(viewModel.entries, [])
        XCTAssertFalse(viewModel.hasHiddenEntries)
        await observe()
        XCTAssertEqual(store.listeners.last?.userID, "user-2")
        XCTAssertEqual(store.listeners.last?.limit, 10)

        userID = "user-1"
        viewModel.refreshUser()
        await observe()
        XCTAssertEqual(store.listeners.last?.limit, 30)
    }

    func testStreamErrorWhilePaging_retriesAndPagesAgain() async {
        limits["user-1"] = 100
        await observe()
        await deliver(30, hasMore: true)
        viewModel.loadMore()
        await observe()

        store.failStream(1)
        await wait { self.viewModel.hasStreamError }
        XCTAssertEqual(viewModel.entries.count, 30)
        assertNoFurtherPage()

        viewModel.retry()
        await observe()
        XCTAssertEqual(store.listeners.last?.limit, 60)
        await deliver(60, hasMore: true)
        XCTAssertFalse(viewModel.hasStreamError)
        await page(to: 90)
    }

    func testWithoutALimit_pagesPastOneHundredAndHidesNothing() async {
        await show(30, hasMore: true)

        for count in [60, 90, 120, 150] {
            await page(to: count)
        }

        XCTAssertNil(viewModel.visibleLimit)
        XCTAssertEqual(viewModel.entries.count, 150)
        XCTAssertFalse(viewModel.hasHiddenEntries)
    }

    // MARK: - Deletion

    func testDeletion_asksFirstAndDeletesOnConfirm() async {
        await show(2)
        let entry = viewModel.entries[1]

        await viewModel.requestDeletion(of: entry)
        XCTAssertEqual(viewModel.pendingDeletion, entry)
        XCTAssertEqual(store.deletions, [])

        await viewModel.confirmDeletion()

        XCTAssertNil(viewModel.pendingDeletion)
        XCTAssertEqual(store.deletions, [.init(id: entry.id, userID: "user-1")])
        XCTAssertEqual(viewModel.entries.count, 2, "Only the stream removes rows")
        XCTAssertFalse(preferences.skipsDeleteConfirmation)

        await viewModel.confirmDeletion()
        XCTAssertEqual(store.deletions.count, 1)
    }

    func testCancel_keepsTheEntryAndStoresNothing() async {
        await show(2)
        await viewModel.requestDeletion(of: viewModel.entries[0])
        viewModel.isDontAskAgainChecked = true

        viewModel.cancelDeletion()

        XCTAssertNil(viewModel.pendingDeletion)
        XCTAssertEqual(store.deletions, [])
        XCTAssertFalse(preferences.skipsDeleteConfirmation)
        await viewModel.requestDeletion(of: viewModel.entries[0])
        XCTAssertFalse(viewModel.isDontAskAgainChecked, "Unchecked each time")
        XCTAssertNotNil(viewModel.pendingDeletion)
    }

    func testDontAskAgain_isStoredOnConfirmAndThenDeletesAtOnce() async {
        await show(3)
        await viewModel.requestDeletion(of: viewModel.entries[0])
        viewModel.isDontAskAgainChecked = true
        XCTAssertFalse(preferences.skipsDeleteConfirmation)

        await viewModel.confirmDeletion()
        await viewModel.requestDeletion(of: viewModel.entries[1])

        XCTAssertTrue(preferences.skipsDeleteConfirmation)
        XCTAssertNil(viewModel.pendingDeletion)
        XCTAssertEqual(store.deletions.map(\.id), [viewModel.entries[0].id, viewModel.entries[1].id])
    }

    func testDeletionError_isShownAndRowStays() async {
        await show(2)
        store.deletionError = RouteHistoryError.failed
        await viewModel.requestDeletion(of: viewModel.entries[0])

        await viewModel.confirmDeletion()

        XCTAssertTrue(viewModel.hasDeletionFailed)
        XCTAssertEqual(viewModel.entries.count, 2)
    }
}
