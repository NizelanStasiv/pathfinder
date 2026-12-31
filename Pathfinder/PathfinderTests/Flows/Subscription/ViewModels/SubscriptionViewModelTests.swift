import FirebaseFirestore
import XCTest
@testable import Pathfinder

@MainActor
final class SubscriptionViewModelTests: XCTestCase {

    private var service: FakeAuthenticationService!
    private var store: FakePremiumStore!
    private var premium: PremiumStatus!

    override func setUp() async throws {
        service = FakeAuthenticationService(currentUser: .stub())
        store = FakePremiumStore()
        premium = PremiumStatus(store: store)
    }

    private func makeViewModel() -> SubscriptionViewModel {
        SubscriptionViewModel(authenticationService: service, premiumStatus: premium)
    }

    private func assertIdle(
        _ viewModel: SubscriptionViewModel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertNil(viewModel.prompt, file: file, line: line)
        XCTAssertNil(viewModel.workingAction, file: file, line: line)
        XCTAssertFalse(viewModel.isWorking, file: file, line: line)
    }

    // MARK: - Content

    func testContent_offersProForTheTestPrice() {
        let viewModel = makeViewModel()

        XCTAssertEqual(viewModel.title, "Pathfinder Pro")
        XCTAssertEqual(viewModel.priceText, "$9.99 per month")
        XCTAssertTrue(viewModel.description.contains("test subscription"), viewModel.description)
        XCTAssertTrue(viewModel.description.contains("will not be charged"), viewModel.description)
    }

    func testBenefits_areLongerHistoryAndMoreTransitCities() throws {
        let benefits = makeViewModel().benefits

        XCTAssertEqual(benefits.map(\.id), ["history", "transit"])
        let history = try XCTUnwrap(benefits.first)
        XCTAssertEqual(history.detail, "Saved paths in history go from 10 to 100.")
        XCTAssertTrue(benefits[1].title.contains("public transport"), benefits[1].title)
        for city in ["Kyiv", "New York", "Lviv", "London", "Tokyo"] {
            XCTAssertTrue(benefits[1].detail.contains(city), benefits[1].detail)
        }
    }

    func testInitialState() {
        let viewModel = makeViewModel()

        assertIdle(viewModel)
        XCTAssertFalse(viewModel.isGuest)
        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertEqual(store.reads, [])
    }

    // MARK: - Request and cancel

    func testRequest_onlyAsksForConfirmation() {
        let viewModel = makeViewModel()

        viewModel.requestPurchase()
        XCTAssertEqual(viewModel.confirmation, .purchase)
        XCTAssertNil(viewModel.notice)

        viewModel.requestRestore()
        XCTAssertEqual(viewModel.confirmation, .restore)

        XCTAssertEqual(store.writes, [])
        XCTAssertEqual(store.reads, [])
    }

    func testCancel_runsNothing() {
        let viewModel = makeViewModel()
        viewModel.requestPurchase()

        viewModel.dismissPrompt()

        assertIdle(viewModel)
        XCTAssertEqual(store.writes, [])
        XCTAssertFalse(viewModel.isSubscribed)
    }

    // MARK: - Purchase

    func testConfirmedPurchase_activatesPro() async {
        let viewModel = makeViewModel()
        viewModel.requestPurchase()

        await viewModel.confirm(.purchase)

        XCTAssertEqual(store.writes, [.init(plan: .pro, userID: "user-1")])
        XCTAssertTrue(viewModel.isSubscribed)
        assertIdle(viewModel)
    }

    /// Closing the alert clears the prompt, possibly before the action runs.
    func testConfirm_afterThePromptWasCleared_stillRuns() async {
        let viewModel = makeViewModel()
        viewModel.requestPurchase()
        viewModel.dismissPrompt()

        await viewModel.confirm(.purchase)

        XCTAssertTrue(viewModel.isSubscribed)
    }

    func testFailedPurchase_saysWhy() async {
        let offline: [any Error] = [
            AuthenticationError.network,
            NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.unavailable.rawValue),
            URLError(.notConnectedToInternet)
        ]
        let other: [any Error] = [
            CocoaError(.fileReadUnknown),
            NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue)
        ]
        let cases: [(any Error, SubscriptionNotice.Failure)] =
            offline.map { ($0, .offline) } + other.map { ($0, .unknown) }
        for (error, failure) in cases {
            store.writeError = error
            let viewModel = makeViewModel()

            await viewModel.confirm(.purchase)

            XCTAssertEqual(viewModel.notice, .failed(.purchase, failure), "\(error)")
            XCTAssertFalse(viewModel.isSubscribed)
            XCTAssertFalse(viewModel.isWorking)
        }
    }

    func testPurchase_overAnUnrecognizedPlan_saysSo() async throws {
        try await premium.refresh(for: "user-1")
        store.writeError = PremiumError.unrecognizedPlan
        let viewModel = makeViewModel()

        await viewModel.confirm(.purchase)

        XCTAssertEqual(viewModel.notice, .failed(.purchase, .unrecognizedPlan))
        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertFalse(viewModel.isWorking)
        XCTAssertEqual(premium.historyLimit(for: "user-1"), PremiumStatus.freeHistoryLimit)
    }

    func testPurchase_canBeRetriedAfterAFailure() async {
        store.writeError = AuthenticationError.network
        let viewModel = makeViewModel()
        await viewModel.confirm(.purchase)
        store.writeError = nil

        viewModel.requestPurchase()
        XCTAssertEqual(viewModel.confirmation, .purchase)
        await viewModel.confirm(.purchase)

        XCTAssertTrue(viewModel.isSubscribed)
        XCTAssertNil(viewModel.prompt)
    }

    // MARK: - Restore

    func testRestore_withAStoredPlan_activatesIt() async {
        store.plans["user-1"] = .pro
        let viewModel = makeViewModel()

        await viewModel.confirm(.restore)

        XCTAssertEqual(viewModel.notice, .restored)
        XCTAssertTrue(viewModel.isSubscribed)
        XCTAssertEqual(store.reads, ["user-1"])
        XCTAssertEqual(store.writes, [])
        XCTAssertFalse(viewModel.isWorking)
    }

    func testRestore_withoutAPlan_saysSo() async {
        let viewModel = makeViewModel()

        await viewModel.confirm(.restore)

        XCTAssertEqual(viewModel.notice, .nothingToRestore)
        XCTAssertFalse(viewModel.isSubscribed)
    }

    func testRestore_failures() async {
        let cases: [(any Error, SubscriptionNotice.Failure)] = [
            (PremiumError.unrecognizedPlan, .unrecognizedPlan),
            (AuthenticationError.network, .offline),
            (CocoaError(.fileReadUnknown), .unknown)
        ]
        for (error, failure) in cases {
            store.readError = error
            let viewModel = makeViewModel()

            await viewModel.confirm(.restore)

            XCTAssertEqual(viewModel.notice, .failed(.restore, failure), "\(error)")
            XCTAssertFalse(viewModel.isSubscribed)
            XCTAssertFalse(viewModel.isWorking)
        }
    }

    // MARK: - Guest and account changes

    func testGuest_isWarnedButNothingRuns() async {
        service.currentUser = nil
        let viewModel = makeViewModel()
        XCTAssertTrue(viewModel.isGuest)
        XCTAssertFalse(viewModel.isSubscribed)

        for action in [SubscriptionAction.purchase, .restore] {
            viewModel.requestPurchase()
            XCTAssertEqual(viewModel.confirmation, .purchase)

            await viewModel.confirm(action)

            assertIdle(viewModel)
        }
        XCTAssertEqual(store.writes, [])
        XCTAssertEqual(store.reads, [])
    }

    func testSignOutBeforeConfirming_runsNothing() async {
        let viewModel = makeViewModel()
        viewModel.requestPurchase()
        service.currentUser = nil

        await viewModel.confirm(.purchase)

        XCTAssertTrue(viewModel.isGuest)
        XCTAssertEqual(store.writes, [])
        assertIdle(viewModel)
    }

    func testRequest_readsTheCurrentUserAgain() async {
        service.currentUser = nil
        let viewModel = makeViewModel()
        service.currentUser = .stub(id: "user-2")

        viewModel.requestPurchase()
        XCTAssertFalse(viewModel.isGuest)
        await viewModel.confirm(.purchase)

        XCTAssertEqual(store.writes, [.init(plan: .pro, userID: "user-2")])
    }

    // MARK: - While working and when subscribed

    func testWhileWorking_otherRequestsAreIgnored() async {
        let viewModel = makeViewModel()
        let reached = expectation(description: "write running")
        store.writeGate.onReached = { reached.fulfill() }
        let first = Task { await viewModel.confirm(.purchase) }
        await fulfillment(of: [reached], timeout: 5)
        store.writeGate.onReached = nil
        XCTAssertEqual(viewModel.workingAction, .purchase)
        XCTAssertTrue(viewModel.isWorking)

        await viewModel.confirm(.purchase)
        await viewModel.confirm(.restore)
        viewModel.requestPurchase()
        viewModel.requestRestore()

        XCTAssertEqual(store.writes.count, 1)
        XCTAssertEqual(store.reads, [])
        XCTAssertNil(viewModel.prompt)
        XCTAssertEqual(viewModel.workingAction, .purchase)
        store.writeGate.open()
        await first.value
        assertIdle(viewModel)
        XCTAssertTrue(viewModel.isSubscribed)
    }

    func testSubscriber_cannotBuyAgainButCanRestore() async throws {
        try await premium.activate(.pro, for: "user-1")
        store.plans["user-1"] = .pro
        let viewModel = makeViewModel()
        XCTAssertTrue(viewModel.isSubscribed)

        viewModel.requestPurchase()
        XCTAssertNil(viewModel.prompt)

        viewModel.requestRestore()
        XCTAssertEqual(viewModel.confirmation, .restore)
    }

    // MARK: - Ending the subscription

    private func makeSubscriber() async throws -> SubscriptionViewModel {
        try await premium.activate(.pro, for: "user-1")
        return makeViewModel()
    }

    func testEndSubscription_withoutOne_asksNothing() {
        let viewModel = makeViewModel()

        viewModel.requestEndSubscription()

        assertIdle(viewModel)
        XCTAssertEqual(store.removals, [])
    }

    func testEndSubscription_asGuest_asksNothing() {
        service.currentUser = nil
        let viewModel = makeViewModel()

        viewModel.requestEndSubscription()

        XCTAssertNil(viewModel.prompt)
    }

    func testEndSubscription_onlyAsksForConfirmationAndCanBeKept() async throws {
        let viewModel = try await makeSubscriber()

        viewModel.requestEndSubscription()
        XCTAssertEqual(viewModel.confirmation, .endSubscription)
        viewModel.dismissPrompt()

        assertIdle(viewModel)
        XCTAssertEqual(store.removals, [])
        XCTAssertTrue(viewModel.isSubscribed)
        XCTAssertEqual(viewModel.endedSubscriptionCount, 0)
    }

    func testConfirmedEndSubscription_endsPro_andItCanBeBoughtAgain() async throws {
        let viewModel = try await makeSubscriber()
        viewModel.requestEndSubscription()

        await viewModel.confirm(.endSubscription)

        XCTAssertEqual(store.removals, ["user-1"])
        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertEqual(viewModel.endedSubscriptionCount, 1)
        assertIdle(viewModel)

        viewModel.requestPurchase()
        XCTAssertEqual(viewModel.confirmation, .purchase)
        await viewModel.confirm(.purchase)
        XCTAssertTrue(viewModel.isSubscribed)

        viewModel.requestEndSubscription()
        await viewModel.confirm(.endSubscription)
        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertEqual(viewModel.endedSubscriptionCount, 2)
    }

    func testFailedEndSubscription_saysWhyAndKeepsPro() async throws {
        let viewModel = try await makeSubscriber()
        let cases: [(any Error, SubscriptionNotice.Failure)] = [
            (AuthenticationError.network, .offline),
            (CocoaError(.fileReadUnknown), .unknown)
        ]
        for (error, failure) in cases {
            store.removalError = error

            await viewModel.confirm(.endSubscription)

            XCTAssertEqual(viewModel.notice, .failed(.endSubscription, failure), "\(error)")
            XCTAssertTrue(viewModel.isSubscribed)
            XCTAssertFalse(viewModel.isWorking)
            XCTAssertEqual(viewModel.endedSubscriptionCount, 0)
        }
    }

    /// The status becomes unknown, which is not an ended subscription.
    func testEndSubscription_overAnUnrecognizedPlan_saysSoAndCountsNothing() async throws {
        let viewModel = try await makeSubscriber()
        store.removalError = PremiumError.unrecognizedPlan

        await viewModel.confirm(.endSubscription)

        XCTAssertEqual(viewModel.notice, .failed(.endSubscription, .unrecognizedPlan))
        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertFalse(viewModel.isWorking)
        XCTAssertEqual(viewModel.endedSubscriptionCount, 0)
    }

    func testWhileEndingTheSubscription_otherActionsAreIgnored() async throws {
        let viewModel = try await makeSubscriber()
        let reached = expectation(description: "removal running")
        store.removalGate.onReached = { reached.fulfill() }
        let first = Task { await viewModel.confirm(.endSubscription) }
        await fulfillment(of: [reached], timeout: 5)
        store.removalGate.onReached = nil
        XCTAssertEqual(viewModel.workingAction, .endSubscription)
        XCTAssertTrue(viewModel.isWorking)

        await viewModel.confirm(.endSubscription)
        await viewModel.confirm(.restore)
        viewModel.requestEndSubscription()
        viewModel.requestRestore()

        XCTAssertEqual(store.removals.count, 1)
        XCTAssertEqual(store.reads, [])
        XCTAssertNil(viewModel.prompt)
        store.removalGate.open()
        await first.value
        assertIdle(viewModel)
        XCTAssertFalse(viewModel.isSubscribed)
    }

    // MARK: - Notices

    func testNoticeTexts() {
        let cases: [(SubscriptionNotice, String, String)] = [
            (.restored, "Purchase restored", "is active"),
            (.nothingToRestore, "No subscription found", "no Pathfinder Pro subscription"),
            (.failed(.purchase, .offline), "Couldn't complete purchase", "internet connection"),
            (.failed(.restore, .unrecognizedPlan), "Couldn't restore purchase", "Update the app"),
            (.failed(.restore, .unknown), "Couldn't restore purchase", "Something went wrong"),
            (.failed(.endSubscription, .offline), "Couldn't cancel subscription", "internet connection")
        ]
        for (notice, title, part) in cases {
            XCTAssertEqual(notice.title, title)
            XCTAssertTrue(notice.message.contains(part), notice.message)
        }
    }
}
