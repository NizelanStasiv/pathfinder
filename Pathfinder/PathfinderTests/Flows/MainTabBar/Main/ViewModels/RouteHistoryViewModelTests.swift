import XCTest
@testable import Pathfinder

@MainActor
final class RouteHistoryViewModelTests: XCTestCase {

    private var store: FakeRouteHistoryStore!
    private var userID: String?
    private var preferences: RouteHistoryPreferences!
    private var viewModel: RouteHistoryViewModel!
    private var observations: [Task<Void, Never>] = []

    override func setUp() async throws {
        store = FakeRouteHistoryStore()
        userID = "user-1"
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
            preferences: preferences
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
