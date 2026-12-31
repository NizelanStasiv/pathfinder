import XCTest
@testable import Pathfinder

@MainActor
final class AccountViewModelTests: XCTestCase {

    func testInit_withoutArgument_usesDefaultTitle() {
        let viewModel = AccountViewModel()

        XCTAssertEqual(viewModel.title, "Account")
        XCTAssertEqual(viewModel.model, AccountModel(title: "Account"))
    }

    func testInit_withModel_exposesInjectedModelAndTitle() {
        let model = AccountModel(title: "Injected title")

        let viewModel = AccountViewModel(model: model)

        XCTAssertEqual(viewModel.model, model)
        XCTAssertEqual(viewModel.title, "Injected title")
    }

    func testTitle_withEmptyModelTitle_isEmpty() {
        let viewModel = AccountViewModel(model: AccountModel(title: ""))

        XCTAssertEqual(viewModel.title, "")
    }
}

@MainActor
final class AccountViewModelAuthenticationTests: XCTestCase {

    private func viewModel(
        displayName: String? = "Ada Lovelace",
        email: String? = "ada@example.com"
    ) -> AccountViewModel {
        AccountViewModel(
            authenticationService: FakeAuthenticationService(
                currentUser: .stub(displayName: displayName, email: email)
            )
        )
    }

    func testGuest_hasNoUserDetails() {
        let viewModel = AccountViewModel(authenticationService: FakeAuthenticationService())

        XCTAssertNil(viewModel.user)
        XCTAssertNil(viewModel.email)
        XCTAssertNil(viewModel.initials)
        XCTAssertNil(viewModel.failure)
        XCTAssertFalse(viewModel.isDeletingAccount)
    }

    func testSignedIn_exposesNameEmailAndInitials() {
        let viewModel = viewModel()

        XCTAssertEqual(viewModel.displayName, "Ada Lovelace")
        XCTAssertEqual(viewModel.email, "ada@example.com")
        XCTAssertEqual(viewModel.initials, "AL")
    }

    func testInitials_edgeCases() {
        let cases: [(String?, String?)] = [
            ("ada", "A"),
            ("Ada King Lovelace", "AK"),
            ("  ada \n  lovelace  ", "AL"),
            ("іван франко", "ІФ"),
            ("", nil),
            ("   ", nil),
            (nil, nil)
        ]
        for (name, initials) in cases {
            XCTAssertEqual(viewModel(displayName: name).initials, initials, "\(String(describing: name))")
        }
    }

    func testBlankNameAndEmail_useFallbackAndNoEmail() {
        for blank in [nil, "", " \n "] {
            let viewModel = viewModel(displayName: blank, email: blank)

            XCTAssertEqual(viewModel.displayName, "Signed in")
            XCTAssertNil(viewModel.email)
        }
    }

    func testNameAndEmail_areTrimmed() {
        let viewModel = viewModel(displayName: " Ada ", email: " ada@example.com\n")

        XCTAssertEqual(viewModel.displayName, "Ada")
        XCTAssertEqual(viewModel.email, "ada@example.com")
    }

    func testRefresh_followsTheService() {
        let service = FakeAuthenticationService()
        let viewModel = AccountViewModel(authenticationService: service)
        service.currentUser = .stub()
        XCTAssertNil(viewModel.user)

        viewModel.refresh()
        XCTAssertEqual(viewModel.user, .stub())

        service.currentUser = nil
        viewModel.refresh()
        XCTAssertNil(viewModel.user)
    }

    func testSignOut_success_clearsUser() {
        let service = FakeAuthenticationService(currentUser: .stub())
        let viewModel = AccountViewModel(authenticationService: service)

        XCTAssertTrue(viewModel.signOut())

        XCTAssertNil(viewModel.user)
        XCTAssertNil(viewModel.failure)
        XCTAssertEqual(service.signOutCount, 1)
    }

    func testSignOut_failure_keepsUserAndShowsMessage() {
        let service = FakeAuthenticationService(currentUser: .stub())
        service.signOutError = AuthenticationError.unknown
        let viewModel = AccountViewModel(authenticationService: service)

        XCTAssertFalse(viewModel.signOut())

        XCTAssertNotNil(viewModel.user)
        XCTAssertEqual(
            viewModel.failure,
            .init(title: "Couldn't sign out", message: "Something went wrong. Please try again.")
        )
        viewModel.dismissError()
        XCTAssertNil(viewModel.failure)
    }

    func testSignOut_failure_stillRefreshesUser() {
        let service = FakeAuthenticationService(currentUser: .stub())
        let viewModel = AccountViewModel(authenticationService: service)
        service.signOutError = AuthenticationError.unknown
        service.currentUser = nil

        XCTAssertFalse(viewModel.signOut())

        XCTAssertNil(viewModel.user)
        XCTAssertNotNil(viewModel.failure)
    }

    func testDelete_failureOrCancel_stillRefreshesUser() async {
        for error in [AuthenticationError.network, .cancelled] {
            let service = FakeAuthenticationService(currentUser: .stub())
            let viewModel = AccountViewModel(authenticationService: service)
            service.deleteError = error
            service.currentUser = nil

            let deleted = await viewModel.deleteAccount()

            XCTAssertFalse(deleted)
            XCTAssertNil(viewModel.user, "\(error)")
        }
    }

    func testDelete_success_clearsUser() async {
        let service = FakeAuthenticationService(currentUser: .stub())
        let viewModel = AccountViewModel(authenticationService: service)

        let deleted = await viewModel.deleteAccount()

        XCTAssertTrue(deleted)
        XCTAssertNil(viewModel.user)
        XCTAssertNil(viewModel.failure)
        XCTAssertFalse(viewModel.isDeletingAccount)
    }

    func testDelete_cancelled_isSilentAndKeepsUser() async {
        let service = FakeAuthenticationService(currentUser: .stub())
        service.deleteError = AuthenticationError.cancelled
        let viewModel = AccountViewModel(authenticationService: service)

        let deleted = await viewModel.deleteAccount()

        XCTAssertFalse(deleted)
        XCTAssertNotNil(viewModel.user)
        XCTAssertNil(viewModel.failure)
        XCTAssertFalse(viewModel.isDeletingAccount)
    }

    func testDelete_failure_showsMessageAndRetryClearsIt() async {
        let service = FakeAuthenticationService(currentUser: .stub())
        service.deleteError = AuthenticationError.accountMismatch
        let viewModel = AccountViewModel(authenticationService: service)

        let deleted = await viewModel.deleteAccount()

        XCTAssertFalse(deleted)
        XCTAssertNotNil(viewModel.user)
        XCTAssertEqual(
            viewModel.failure,
            .init(title: "Couldn't delete account", message: "Use the account you are signed in with.")
        )
        service.deleteError = nil
        let retried = await viewModel.deleteAccount()
        XCTAssertTrue(retried)
        XCTAssertNil(viewModel.failure)
    }

    func testDelete_whileRunning_ignoresSecondCallAndSignOut() async {
        let service = FakeAuthenticationService(currentUser: .stub())
        let viewModel = AccountViewModel(authenticationService: service)
        let reached = expectation(description: "deletion running")
        service.deletionGate.onReached = { reached.fulfill() }
        let first = Task { await viewModel.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)
        XCTAssertTrue(viewModel.isDeletingAccount)

        service.deletionGate.onReached = nil
        let second = await viewModel.deleteAccount()
        let signedOut = viewModel.signOut()

        XCTAssertFalse(second)
        XCTAssertFalse(signedOut)
        XCTAssertEqual(service.deleteCount, 1)
        XCTAssertEqual(service.signOutCount, 0)
        service.deletionGate.open()
        let deleted = await first.value
        XCTAssertTrue(deleted)
        XCTAssertFalse(viewModel.isDeletingAccount)
    }
}

@MainActor
final class AccountViewModelHistoryTests: XCTestCase {

    private var service: FakeAuthenticationService!
    private var store: FakeRouteHistoryStore!

    override func setUp() async throws {
        service = FakeAuthenticationService(currentUser: .stub())
        store = FakeRouteHistoryStore()
    }

    private func makeViewModel() -> AccountViewModel {
        AccountViewModel(authenticationService: service, routeHistoryStore: store)
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    func testGuest_isInactiveAndCannotEnable() async {
        service.currentUser = nil
        let viewModel = makeViewModel()

        viewModel.setSavingHistory(true)
        await viewModel.loadHistoryUsage()

        XCTAssertFalse(viewModel.isSavingHistory)
        XCTAssertEqual(viewModel.historyUsage, .unknown)
        XCTAssertEqual(viewModel.historyUsageText, "\u{2014}")
        XCTAssertEqual(store.preferenceWrites, [])
        XCTAssertEqual(store.usageRequests, [])
    }

    func testToggle_isKeptPerUser() {
        let viewModel = makeViewModel()
        XCTAssertFalse(viewModel.isSavingHistory)

        viewModel.setSavingHistory(true)
        XCTAssertTrue(viewModel.isSavingHistory)
        XCTAssertEqual(store.enabledUsers, ["user-1"])
        XCTAssertTrue(makeViewModel().isSavingHistory)

        service.currentUser = .stub(id: "user-2")
        viewModel.refresh()
        XCTAssertFalse(viewModel.isSavingHistory)

        service.currentUser = .stub()
        viewModel.refresh()
        XCTAssertTrue(viewModel.isSavingHistory)

        viewModel.setSavingHistory(false)
        XCTAssertFalse(viewModel.isSavingHistory)
        XCTAssertEqual(store.enabledUsers, [])
    }

    func testUsageText_countsAndUnits() async {
        let cases: [(Int, Int64, String, ByteCountFormatStyle.Units)] = [
            (1, 1_000, "1 path", .kb),
            (2, 20_000, "2 paths", .kb),
            (12, 1_400_000, "12 paths", .mb),
            (999, 3_200_000_000, "999 paths", .gb)
        ]
        let viewModel = makeViewModel()
        for (count, bytes, paths, unit) in cases {
            store.usageByUser["user-1"] = RouteHistoryUsage(count: count, sizeInBytes: bytes)

            await viewModel.loadHistoryUsage()

            // The same locale as the app, with only the expected unit allowed.
            let size = bytes.formatted(
                ByteCountFormatStyle(style: .file, allowedUnits: unit, spellsOutZero: false)
            )
            XCTAssertEqual(viewModel.historyUsageText, "\(paths) \u{00B7} \(size)")
        }
    }

    /// The sizes are to be given in KB, MB or GB, also below one kilobyte.
    func testUsageText_belowOneKilobyte_isNotGivenInBytes() async {
        let viewModel = makeViewModel()
        for (count, bytes) in [(0, Int64(0)), (1, 500)] {
            store.usageByUser["user-1"] = RouteHistoryUsage(count: count, sizeInBytes: bytes)

            await viewModel.loadHistoryUsage()

            XCTAssertTrue(viewModel.historyUsageText.hasPrefix("\(count) path"), viewModel.historyUsageText)
            XCTAssertFalse(viewModel.historyUsageText.contains("byte"), viewModel.historyUsageText)
        }
    }

    func testUsageText_smallSizesRoundUpToATenthOfAKilobyte() async {
        let cases: [(Int64, Double)] = [
            (-1, 0), (0, 0), (1, 0.1), (100, 0.1), (101, 0.2), (500, 0.5), (901, 1), (999, 1), (1_000, 1)
        ]
        let viewModel = makeViewModel()
        for (bytes, kilobytes) in cases {
            store.usageByUser["user-1"] = RouteHistoryUsage(count: 2, sizeInBytes: bytes)

            await viewModel.loadHistoryUsage()

            let text = viewModel.historyUsageText
            XCTAssertTrue(text.hasPrefix("2 paths \u{00B7} \(kilobytes.formatted())"), "\(bytes): \(text)")
            XCTAssertFalse(text.contains("byte"), "\(bytes): \(text)")
        }
    }

    func testLoadFailure_showsUnavailableAndLaterLoadRecovers() async {
        store.usageError = CocoaError(.fileReadNoPermission)
        let viewModel = makeViewModel()

        await viewModel.loadHistoryUsage()
        XCTAssertEqual(viewModel.historyUsage, .unavailable)
        XCTAssertEqual(viewModel.historyUsageText, "Unavailable")
        XCTAssertNil(viewModel.failure)

        store.usageError = nil
        await viewModel.loadHistoryUsage()
        XCTAssertEqual(viewModel.historyUsage, .loaded(RouteHistoryUsage()))
    }

    func testStaleResultOfAnEarlierUser_isDropped() async {
        store.holdsUsage = true
        let viewModel = makeViewModel()
        let load = Task { await viewModel.loadHistoryUsage() }
        await wait { self.store.isUsagePending(0) }

        service.currentUser = .stub(id: "user-2")
        viewModel.refresh()
        store.answerUsage(0, with: .success(RouteHistoryUsage(count: 5, sizeInBytes: 5)))
        await load.value

        XCTAssertEqual(viewModel.historyUsage, .unknown)
    }

    func testRefresh_toAnotherUser_clearsLoadedNumbers() async {
        store.usageByUser["user-1"] = RouteHistoryUsage(count: 5, sizeInBytes: 5)
        let viewModel = makeViewModel()
        await viewModel.loadHistoryUsage()

        viewModel.refresh()
        XCTAssertEqual(viewModel.historyUsage, .loaded(RouteHistoryUsage(count: 5, sizeInBytes: 5)))
        service.currentUser = .stub(id: "user-2")
        viewModel.refresh()

        XCTAssertEqual(viewModel.historyUsage, .unknown)
    }

    func testStaleResultOfAnEarlierRequest_isDropped() async {
        store.holdsUsage = true
        let viewModel = makeViewModel()
        let first = Task { await viewModel.loadHistoryUsage() }
        await wait { self.store.isUsagePending(0) }
        let second = Task { await viewModel.loadHistoryUsage() }
        await wait { self.store.isUsagePending(1) }

        store.answerUsage(1, with: .success(RouteHistoryUsage(count: 2, sizeInBytes: 2)))
        await second.value
        store.answerUsage(0, with: .failure(CocoaError(.fileReadUnknown)))
        await first.value

        XCTAssertEqual(viewModel.historyUsage, .loaded(RouteHistoryUsage(count: 2, sizeInBytes: 2)))
    }

    func testAccountDeletion_clearsThePreferenceOfThatUserOnly() async {
        store.enabledUsers = ["user-1", "user-2"]
        store.usageByUser["user-1"] = RouteHistoryUsage(count: 3, sizeInBytes: 3)
        let viewModel = makeViewModel()
        await viewModel.loadHistoryUsage()

        let deleted = await viewModel.deleteAccount()

        XCTAssertTrue(deleted)
        XCTAssertEqual(store.clearedUserIDs, ["user-1"])
        // The paths go with the account, inside the authentication service.
        XCTAssertEqual(store.deletedUserIDs, [])
        XCTAssertEqual(store.enabledUsers, ["user-2"])
        XCTAssertFalse(viewModel.isSavingHistory)
        XCTAssertEqual(viewModel.historyUsage, .unknown)
    }

    func testFailedAccountDeletion_keepsThePreference() async {
        store.enabledUsers = ["user-1"]
        for error in [AuthenticationError.network, .cancelled] {
            service.deleteError = error
            let viewModel = makeViewModel()

            let deleted = await viewModel.deleteAccount()

            XCTAssertFalse(deleted)
            XCTAssertTrue(viewModel.isSavingHistory)
        }
        XCTAssertEqual(store.clearedUserIDs, [])
        XCTAssertEqual(store.deletedUserIDs, [])
    }

    func testToggle_duringAccountDeletion_isIgnored() async {
        let viewModel = makeViewModel()
        let reached = expectation(description: "deletion running")
        service.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { await viewModel.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        viewModel.setSavingHistory(true)

        XCTAssertFalse(viewModel.isSavingHistory)
        XCTAssertEqual(store.preferenceWrites, [])
        service.deletionGate.open()
        _ = await deletion.value
    }

    func testSignOut_keepsHistory() {
        store.enabledUsers = ["user-1"]
        let viewModel = makeViewModel()

        XCTAssertTrue(viewModel.signOut())

        XCTAssertFalse(viewModel.isSavingHistory)
        XCTAssertEqual(store.enabledUsers, ["user-1"])
        XCTAssertEqual(store.deletedUserIDs, [])
        XCTAssertEqual(store.clearedUserIDs, [])
    }

    // MARK: - Deleting all paths

    private func loaded(_ count: Int) async -> AccountViewModel {
        store.usageByUser["user-1"] = RouteHistoryUsage(count: count, sizeInBytes: Int64(count) * 100)
        let viewModel = makeViewModel()
        await viewModel.loadHistoryUsage()
        return viewModel
    }

    func testDeleteButtonAndMessage_followTheUsage() async {
        let unknown = makeViewModel()
        XCTAssertFalse(unknown.canDeleteHistory)
        XCTAssertEqual(unknown.savedPathCount, 0)
        XCTAssertEqual(
            unknown.historyDeletionMessage,
            "All saved paths will be deleted from your account. This cannot be undone."
        )

        let cases: [(Int, Bool, String)] = [
            (0, false, "0 saved paths will be deleted from your account. This cannot be undone."),
            (1, true, "1 saved path will be deleted from your account. This cannot be undone."),
            (7, true, "7 saved paths will be deleted from your account. This cannot be undone.")
        ]
        for (count, canDelete, message) in cases {
            let viewModel = await loaded(count)

            XCTAssertEqual(viewModel.savedPathCount, count)
            XCTAssertEqual(viewModel.canDeleteHistory, canDelete, "\(count)")
            XCTAssertEqual(viewModel.historyDeletionMessage, message)
        }

        store.usageError = RouteHistoryError.offline
        await unknown.loadHistoryUsage()
        XCTAssertTrue(unknown.canDeleteHistory, "There may be paths that could not be counted")
        XCTAssertEqual(
            unknown.historyDeletionMessage,
            "All saved paths will be deleted from your account. This cannot be undone."
        )
    }

    func testDeleteHistory_guest_doesNothing() async {
        service.currentUser = nil
        let viewModel = makeViewModel()

        let deleted = await viewModel.deleteHistory()

        XCTAssertFalse(deleted)
        XCTAssertFalse(viewModel.canDeleteHistory)
        XCTAssertEqual(store.deletedUserIDs, [])
    }

    func testDeleteHistory_success_reloadsUsageAndKeepsThePreference() async {
        store.enabledUsers = ["user-1"]
        let viewModel = await loaded(3)

        let deleted = await viewModel.deleteHistory()

        XCTAssertTrue(deleted)
        XCTAssertEqual(store.deletedUserIDs, ["user-1"])
        XCTAssertEqual(viewModel.historyUsage, .loaded(RouteHistoryUsage()))
        XCTAssertFalse(viewModel.canDeleteHistory)
        XCTAssertFalse(viewModel.isDeletingHistory)
        XCTAssertNil(viewModel.failure)
        XCTAssertTrue(viewModel.isSavingHistory)
        XCTAssertEqual(store.clearedUserIDs, [])
    }

    func testDeleteHistory_failure_showsMessageReloadsUsageAndRetrySucceeds() async {
        let cases: [(any Error, String)] = [
            (
                RouteHistoryError.offline,
                "Check your internet connection and try again. "
                    + "Some paths may still be removed once the connection is back."
            ),
            (RouteHistoryError.failed, "Something went wrong. Please try again."),
            (CocoaError(.fileReadUnknown), "Something went wrong. Please try again.")
        ]
        for (error, message) in cases {
            let viewModel = await loaded(3)
            store.deletionError = error
            let requests = store.usageRequests.count

            let deleted = await viewModel.deleteHistory()

            XCTAssertFalse(deleted)
            XCTAssertEqual(viewModel.failure, .init(title: "Couldn't delete saved paths", message: message))
            XCTAssertEqual(store.usageRequests.count, requests + 1, "Some paths may be gone")
            XCTAssertFalse(viewModel.isDeletingHistory)
            XCTAssertTrue(viewModel.canDeleteHistory)

            store.deletionError = nil
            let retried = await viewModel.deleteHistory()
            XCTAssertTrue(retried)
            XCTAssertNil(viewModel.failure)
        }
    }

    func testDeleteHistory_whileRunning_blocksSecondCallSignOutAndAccountDeletion() async {
        let viewModel = await loaded(3)
        let reached = expectation(description: "removal running")
        store.deleteAllGate.onReached = { reached.fulfill() }
        let first = Task { await viewModel.deleteHistory() }
        await fulfillment(of: [reached], timeout: 5)
        store.deleteAllGate.onReached = nil
        XCTAssertTrue(viewModel.isDeletingHistory)
        XCTAssertFalse(viewModel.canDeleteHistory)

        let second = await viewModel.deleteHistory()
        let signedOut = viewModel.signOut()
        let accountDeleted = await viewModel.deleteAccount()

        XCTAssertFalse(second)
        XCTAssertFalse(signedOut)
        XCTAssertFalse(accountDeleted)
        XCTAssertEqual(store.deletedUserIDs, ["user-1"])
        XCTAssertEqual(service.signOutCount, 0)
        XCTAssertEqual(service.deleteCount, 0)
        store.deleteAllGate.open()
        let deleted = await first.value
        XCTAssertTrue(deleted)
        XCTAssertFalse(viewModel.isDeletingHistory)
    }

    func testDeleteHistory_duringAccountDeletion_isIgnored() async {
        let viewModel = await loaded(3)
        let reached = expectation(description: "deletion running")
        service.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { await viewModel.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        let deleted = await viewModel.deleteHistory()

        XCTAssertFalse(deleted)
        XCTAssertFalse(viewModel.canDeleteHistory)
        XCTAssertEqual(store.deletedUserIDs, [])
        service.deletionGate.open()
        _ = await deletion.value
    }
}

@MainActor
final class AccountViewModelPremiumTests: XCTestCase {

    private var service: FakeAuthenticationService!
    private var store: FakePremiumStore!
    private var premium: PremiumStatus!

    override func setUp() async throws {
        service = FakeAuthenticationService(currentUser: .stub())
        store = FakePremiumStore()
        premium = PremiumStatus(store: store)
    }

    private func makeViewModel(history: FakeRouteHistoryStore? = nil) -> AccountViewModel {
        AccountViewModel(
            authenticationService: service,
            routeHistoryStore: history ?? FakeRouteHistoryStore(),
            premiumStatus: premium
        )
    }

    func testGuest_isNotSubscribed() async throws {
        try await premium.activate(.pro, for: "user-1")
        service.currentUser = nil

        XCTAssertFalse(makeViewModel().isSubscribed)
    }

    func testIsSubscribed_followsThePlanOfTheCurrentUser() async throws {
        let viewModel = makeViewModel()
        XCTAssertFalse(viewModel.isSubscribed)

        try await premium.activate(.pro, for: "user-1")
        XCTAssertTrue(viewModel.isSubscribed)

        service.currentUser = .stub(id: "user-2")
        viewModel.refresh()
        XCTAssertFalse(viewModel.isSubscribed)
    }

    func testSubscriptionViewModel_sharesTheUserAndStatus() async {
        let viewModel = makeViewModel()

        await viewModel.makeSubscriptionViewModel().confirm(.purchase)

        XCTAssertEqual(store.writes, [.init(plan: .pro, userID: "user-1")])
        XCTAssertTrue(viewModel.isSubscribed)
    }

    func testAccountDeletion_forgetsThePlanAndTheSavingChoiceOfThatUserOnly() async throws {
        try await premium.activate(.pro, for: "user-1")
        try await premium.activate(.pro, for: "user-2")
        let history = FakeRouteHistoryStore()
        let viewModel = makeViewModel(history: history)

        let deleted = await viewModel.deleteAccount()

        XCTAssertTrue(deleted)
        XCTAssertEqual(history.clearedUserIDs, ["user-1"])
        XCTAssertNil(premium.plan(for: "user-1"))
        XCTAssertEqual(premium.historyLimit(for: "user-1"), PremiumStatus.freeHistoryLimit)
        XCTAssertEqual(premium.plan(for: "user-2"), .pro)
        XCTAssertFalse(viewModel.isSubscribed)
    }

    func testFailedAccountDeletion_keepsThePlan() async throws {
        try await premium.activate(.pro, for: "user-1")
        for error in [AuthenticationError.network, .cancelled] {
            service.deleteError = error
            let viewModel = makeViewModel()

            let deleted = await viewModel.deleteAccount()

            XCTAssertFalse(deleted)
            XCTAssertTrue(viewModel.isSubscribed, "\(error)")
        }
    }

    func testSignOut_keepsThePlanForTheNextSignIn() async throws {
        try await premium.activate(.pro, for: "user-1")
        let viewModel = makeViewModel()

        XCTAssertTrue(viewModel.signOut())

        XCTAssertFalse(viewModel.isSubscribed)
        XCTAssertEqual(premium.plan(for: "user-1"), .pro)
    }
}
