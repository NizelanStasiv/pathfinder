import XCTest
@testable import Pathfinder

/// What happens to the live route on the map: the offer, the save and its failure.
@MainActor
final class RouteSavingTests: XCTestCase {

    private var store: FakeRouteHistoryStore!
    private var userID: String?
    private var saving: RouteSaving!
    private let firstID = UUID()
    private let secondID = UUID()

    override func setUp() async throws {
        store = FakeRouteHistoryStore()
        store.honorsPreference = true
        userID = "user-1"
        saving = RouteSaving(store: store, currentUserID: { [unowned self] in self.userID })
    }

    override func tearDown() async throws {
        for index in store.saves.indices {
            store.releaseSave()
            store.answerConfirmation(index)
        }
    }

    private func route(_ duration: Double = 60) -> TravelRoute {
        TravelRoute(mode: .walking, geometry: [.home, .work], duration: duration, distance: 1)
    }

    private func show(_ duration: Double = 60, id: UUID? = nil) {
        saving.show(route(duration), id: id ?? firstID, destination: .work)
    }

    private func turnOn() {
        store.setSavingEnabled(true, for: "user-1")
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func finished(_ count: Int, file: StaticString = #filePath, line: UInt = #line) async {
        await wait({ self.store.finishedSaves == count }, file: file, line: line)
        await settle()
    }

    /// Lets queued tasks run, to show that nothing further happens.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
    }

    private func answer(_ index: Int, with error: (any Error)? = nil) async {
        await wait { self.store.isConfirmationPending(index) }
        store.answerConfirmation(index, with: error)
        await wait { self.store.answeredConfirmations.contains(index) }
        await settle()
    }

    // MARK: - Offer

    func testOffer_onlyForASignedInUserWhoNeverChose() async {
        userID = nil
        show()
        saving.refresh()
        await settle()
        XCTAssertFalse(saving.isOfferVisible, "guest")
        XCTAssertEqual(store.saves.count, 0)

        userID = "user-1"
        store.declinedUsers = ["user-1"]
        show()
        XCTAssertFalse(saving.isOfferVisible, "off")
        store.declinedUsers = []
        store.enabledUsers = ["user-1"]
        show()
        XCTAssertFalse(saving.isOfferVisible, "on")

        store.enabledUsers = []
        show()
        XCTAssertTrue(saving.isOfferVisible, "undecided")
        saving.hide()
        XCTAssertFalse(saving.isOfferVisible)
    }

    func testOffer_isNotMadeForASavedPath() async {
        let routes = FakeRouteProvider()
        let locations = FakeLocationProvider()
        let viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            routeHistoryStore: store,
            currentUserID: { "user-1" }
        )
        let observation = Task { await viewModel.observeLocation() }
        defer { observation.cancel() }
        await wait { locations.isObserved }
        locations.send(LocationSnapshot(authorization: .authorized, location: .home))
        await wait { viewModel.location.location == .home }

        viewModel.showSavedRoute(.stub(1))
        viewModel.saving.refresh()
        XCTAssertFalse(viewModel.saving.isOfferVisible)
        await settle()
        XCTAssertEqual(store.saves.count, 0)

        viewModel.setDestination(.work)
        await wait { routes.isPending(0) }
        routes.answer(0, with: .success(route()))
        await wait { viewModel.saving.isOfferVisible }
        viewModel.showSavedRoute(.stub(1))
        viewModel.saving.acceptOffer()

        XCTAssertFalse(viewModel.saving.isOfferVisible)
        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))
    }

    func testAccept_turnsSavingOnAndSavesOnceUnderTheShownID() async {
        show()
        await finished(1)

        saving.acceptOffer()
        await finished(2)
        saving.refresh()
        saving.acceptOffer()
        await settle()

        XCTAssertTrue(store.isSavingEnabled(for: "user-1"))
        XCTAssertFalse(saving.isOfferVisible)
        XCTAssertFalse(saving.hasFailed)
        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
    }

    func testDecline_storesOffAndDoesNotAskAgain() async {
        show()
        await finished(1)

        saving.declineOffer()
        show(90, id: secondID)
        await finished(2)

        XCTAssertFalse(saving.isOfferVisible)
        XCTAssertTrue(store.hasChosenSaving(for: "user-1"))
        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))
    }

    // MARK: - Refresh

    func testRefreshAfterTheAccountSwitch_savesTheShownRouteOnce() async {
        show()
        await finished(1)
        turnOn()

        saving.refresh()
        saving.refresh()
        await finished(2)
        saving.refresh()
        await settle()

        XCTAssertEqual(store.saves.count, 2)
        XCTAssertFalse(saving.isOfferVisible)
    }

    func testQueuedRoute_isSavedOnceMoreUnderTheSameIDAfterOffAndOn() async {
        turnOn()
        show()
        await finished(1)

        store.setSavingEnabled(false, for: "user-1")
        saving.refresh()
        await settle()
        XCTAssertEqual(store.saves.count, 1, "off")
        turnOn()
        saving.refresh()
        saving.refresh()
        await finished(2)
        saving.refresh()
        await settle()

        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
        XCTAssertEqual(store.saves.map(\.route), [route(), route()])
    }

    /// The tab may not have appeared while saving was off.
    func testQueuedRoute_offAndOnBetweenTwoRefreshesSavesItOnceMore() async {
        turnOn()
        show()
        await finished(1)

        store.setSavingEnabled(false, for: "user-1")
        turnOn()
        saving.refresh()
        await finished(2)
        saving.refresh()
        await settle()

        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
    }

    func testQueuedRoute_isNotSavedAgainWithoutANewActivation() async {
        turnOn()
        show()
        await finished(1)

        saving.refresh()
        // Already on, so this is not a new activation.
        turnOn()
        saving.refresh()
        saving.refresh()
        await settle()

        XCTAssertEqual(store.saves.count, 1)
    }

    func testDeleteAll_doesNotBringTheRouteBackUntilSavingIsTurnedOffAndOn() async throws {
        turnOn()
        show()
        await finished(1)

        try await store.deleteAll(for: "user-1")
        saving.refresh()
        await settle()
        XCTAssertEqual(store.saves.count, 1)

        store.setSavingEnabled(false, for: "user-1")
        turnOn()
        saving.refresh()
        await finished(2)

        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
    }

    func testSkippedWrite_isTriedAgainOnRefresh() async {
        turnOn()
        store.skipsSaves = true
        show()
        await finished(1)
        XCTAssertFalse(saving.hasFailed)

        store.skipsSaves = false
        saving.refresh()
        await finished(2)
        saving.refresh()
        await settle()

        XCTAssertEqual(store.saves.count, 2)
    }

    // MARK: - Failure

    func testRejection_showsFailureAndRetrySavesUnderTheSameID() async {
        turnOn()
        store.holdsConfirmations = true
        show()

        await answer(0, with: RouteHistoryError.failed)
        XCTAssertTrue(saving.hasFailed)
        XCTAssertTrue(saving.canRetry)

        saving.retry()
        XCTAssertFalse(saving.hasFailed)
        await answer(1)

        XCTAssertFalse(saving.hasFailed)
        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
    }

    func testRejectionOfAnEarlierRoute_isNotShown() async {
        turnOn()
        store.holdsConfirmations = true
        show(1)
        await finished(1)
        show(2, id: secondID)

        await answer(0, with: RouteHistoryError.failed)

        XCTAssertFalse(saving.hasFailed)
        await answer(1)
        XCTAssertFalse(saving.hasFailed)
    }

    func testRejection_isIgnoredWhenANewerWriteOfTheSameRouteIsQueued() async {
        turnOn()
        store.holdsConfirmations = true
        show()
        await finished(1)
        show()
        await finished(2)

        await answer(0, with: RouteHistoryError.failed)
        XCTAssertFalse(saving.hasFailed)

        await answer(1, with: RouteHistoryError.failed)
        XCTAssertTrue(saving.hasFailed)
    }

    func testAfterAFailure_onlyTurningSavingOffAndOnSavesAgain() async {
        turnOn()
        store.holdsConfirmations = true
        show()
        await answer(0, with: RouteHistoryError.failed)

        saving.refresh()
        await settle()
        XCTAssertTrue(saving.hasFailed)
        XCTAssertEqual(store.saves.count, 1)

        store.setSavingEnabled(false, for: "user-1")
        saving.refresh()
        XCTAssertFalse(saving.hasFailed)
        turnOn()
        saving.refresh()
        await finished(2)

        XCTAssertFalse(saving.hasFailed)
    }

    /// The tab may not have appeared while saving was off.
    func testAfterAFailure_offAndOnBetweenTwoRefreshesSavesAgain() async {
        turnOn()
        store.saveError = RouteHistoryError.failed
        show()
        await finished(1)
        XCTAssertTrue(saving.hasFailed)

        store.saveError = nil
        store.setSavingEnabled(false, for: "user-1")
        turnOn()
        saving.refresh()
        await finished(2)

        XCTAssertFalse(saving.hasFailed)
    }

    func testUnsupportedRoute_cannotBeRetried() async {
        turnOn()
        store.saveError = RouteHistoryError.unsupportedRoute
        show()
        await finished(1)

        XCTAssertTrue(saving.hasFailed)
        XCTAssertFalse(saving.canRetry)
        saving.retry()
        await settle()
        XCTAssertEqual(store.saves.count, 1)

        saving.hide()
        XCTAssertFalse(saving.hasFailed)
        XCTAssertTrue(saving.canRetry)
    }

    // MARK: - User change

    func testUserChange_hidesTheFailureOfThePreviousUser() async {
        turnOn()
        store.holdsConfirmations = true
        show()
        await finished(1)
        userID = "user-2"

        await answer(0, with: RouteHistoryError.failed)

        XCTAssertFalse(saving.hasFailed)
    }

    func testUserChange_toGuestClearsOfferAndFailure() async {
        turnOn()
        store.saveError = RouteHistoryError.failed
        show()
        await finished(1)
        userID = nil

        saving.refresh()
        saving.retry()
        await settle()

        XCTAssertFalse(saving.hasFailed)
        XCTAssertFalse(saving.isOfferVisible)
        XCTAssertEqual(store.saves.count, 1)
    }

    // MARK: - Order

    func testAQueuedButUnconfirmedSave_doesNotHoldBackTheNextOne() async {
        turnOn()
        store.holdsConfirmations = true
        show(1)
        show(2, id: secondID)
        show(3)

        await finished(3)

        XCTAssertEqual(store.saves.map(\.route.duration), [1, 2, 3])
        XCTAssertTrue(store.answeredConfirmations.isEmpty)
    }

    func testSameID_isHandedOverInOrderAndAPendingSaveIsNotRepeated() async {
        turnOn()
        store.holdsSaves = true
        show(1)
        await wait { self.store.saves.count == 1 }
        show(2)
        saving.refresh()
        saving.refresh()
        await settle()
        XCTAssertEqual(store.saves.count, 1, "The second save must wait for the first")

        store.releaseSave()
        await wait { self.store.saves.count == 2 }
        store.releaseSave()
        await finished(2)

        XCTAssertEqual(store.saves.map(\.route.duration), [1, 2])
        XCTAssertEqual(store.saves.map(\.id), [firstID, firstID])
    }

    // MARK: - Trimming

    private var asked: [String] = []

    private func useLimit(_ limit: Int?, onAsk: @escaping () -> Void = {}) {
        saving = RouteSaving(
            store: store,
            currentUserID: { [unowned self] in self.userID },
            historyLimit: { [unowned self] userID in
                self.asked.append(userID)
                onAsk()
                return limit
            }
        )
    }

    func testTrim_runsOnceAfterTheServerConfirmedTheSave() async {
        useLimit(10)
        turnOn()
        store.holdsConfirmations = true
        show()
        await finished(1)
        XCTAssertEqual(asked, [], "Not before the answer")
        XCTAssertEqual(store.trims, [])

        await answer(0)
        saving.refresh()
        await settle()

        XCTAssertEqual(asked, ["user-1"])
        XCTAssertEqual(store.trims, [.init(limit: 10, id: firstID, userID: "user-1")])
    }

    func testTrim_neverAfterARejectedSave() async {
        useLimit(10)
        turnOn()
        store.holdsConfirmations = true
        show()

        await answer(0, with: RouteHistoryError.failed)

        XCTAssertTrue(saving.hasFailed)
        XCTAssertEqual(asked, [])
        XCTAssertEqual(store.trims, [])
    }

    func testTrim_neverAfterASkippedOrFailedSave() async {
        useLimit(10)
        show()
        await finished(1)

        turnOn()
        store.saveError = RouteHistoryError.failed
        show(90, id: secondID)
        await finished(2)

        XCTAssertEqual(asked, [])
        XCTAssertEqual(store.trims, [])
    }

    func testTrim_withoutALimit_removesNothing() async {
        useLimit(nil)
        turnOn()
        show()
        await finished(1)
        await wait { self.asked == ["user-1"] }
        await settle()

        XCTAssertEqual(store.trims, [])
    }

    func testTrim_isSkippedWhenTheUserChangedBeforeTheAnswer() async {
        useLimit(10)
        turnOn()
        store.holdsConfirmations = true
        show()
        await finished(1)
        userID = "user-2"

        await answer(0)

        XCTAssertEqual(asked, [])
        XCTAssertEqual(store.trims, [])
    }

    func testTrim_isSkippedWhenTheUserChangedWhileTheLimitWasRead() async {
        useLimit(10, onAsk: { [unowned self] in self.userID = nil })
        turnOn()
        show()
        await finished(1)
        await wait { self.asked == ["user-1"] }
        await settle()

        XCTAssertEqual(store.trims, [])
    }

    func testTrimFailure_isNotShownAsASaveFailure() async {
        useLimit(10)
        turnOn()
        store.trimError = RouteHistoryError.offline
        show()
        await wait { self.store.trims.count == 1 }
        await settle()

        XCTAssertFalse(saving.hasFailed)
    }

    func testSlowTrim_doesNotDelayTheNextSave() async {
        useLimit(10)
        turnOn()
        let reached = expectation(description: "trim running")
        store.trimGate.onReached = { reached.fulfill() }
        show(1)
        await fulfillment(of: [reached], timeout: 5)
        store.trimGate.onReached = nil

        show(2, id: secondID)
        await finished(2)

        XCTAssertEqual(store.saves.map(\.id), [firstID, secondID])
        store.trimGate.open()
    }
}
