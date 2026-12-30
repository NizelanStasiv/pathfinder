import XCTest
@testable import Pathfinder

@MainActor
final class FirebaseAuthenticationServiceTests: XCTestCase {

    private let googleCredential = ProviderCredential.google(idToken: "g-id", accessToken: "g-access")
    private let appleCredential = ProviderCredential.apple(idToken: "a-id", rawNonce: "nonce", fullName: nil)
    private let session = FakeSessionProvider()
    private let silentCredential = ProviderCredential.google(idToken: "saved-id", accessToken: "saved-access")
    private let store = FakeUserStore()
    private let log = CallLog()
    private lazy var google = FakeCredentialProvider(googleCredential)
    private lazy var apple = FakeCredentialProvider(appleCredential)
    private lazy var service = FirebaseAuthenticationService(
        session: session, google: google, apple: apple, userStore: store
    )

    func testSignIn_google_usesGoogleProviderAndStoresUser() async throws {
        let user = try await service.signIn(with: .google)

        XCTAssertEqual(user, .stub())
        XCTAssertEqual(google.requestCount, 1)
        XCTAssertEqual(apple.requestCount, 0)
        XCTAssertEqual(session.credentials, [googleCredential])
        XCTAssertEqual(store.signIns, [.init(user: .stub(), provider: .google)])
        XCTAssertTrue(store.activities.isEmpty)
    }

    func testSignIn_apple_usesAppleProviderAndStoresUser() async throws {
        _ = try await service.signIn(with: .apple)

        XCTAssertEqual(apple.requestCount, 1)
        XCTAssertEqual(google.requestCount, 0)
        XCTAssertEqual(session.credentials, [appleCredential])
        XCTAssertEqual(store.signIns, [.init(user: .stub(), provider: .apple)])
    }

    func testSignIn_credentialFailure_storesNothingAndMapsError() async {
        google.result = .failure(CancellationError())

        await assertSignInThrows(.cancelled)

        XCTAssertTrue(session.credentials.isEmpty)
        XCTAssertTrue(store.signIns.isEmpty)
    }

    func testSignIn_sessionFailure_storesNothingAndMapsError() async {
        session.result = .failure(URLError(.notConnectedToInternet))

        await assertSignInThrows(.network)

        XCTAssertTrue(store.signIns.isEmpty)
        XCTAssertTrue(store.activities.isEmpty)
    }

    func testCurrentUser_followsSession() {
        XCTAssertNil(service.currentUser)

        session.currentSession = AuthSession(user: .stub(), providers: [.apple])

        XCTAssertEqual(service.currentUser, .stub())
    }

    func testRecordActivity_signedOut_writesNothing() {
        service.recordActivity()

        XCTAssertTrue(store.activities.isEmpty)
        XCTAssertTrue(store.signIns.isEmpty)
    }

    func testRecordActivity_oneProvider_storesThatProvider() {
        session.currentSession = AuthSession(user: .stub(), providers: [.apple])

        service.recordActivity()

        XCTAssertEqual(store.activities, [.init(user: .stub(), provider: .apple)])
        XCTAssertTrue(store.signIns.isEmpty)
    }

    func testRecordActivity_severalOrNoProviders_leavesProviderUnset() {
        for providers in [[AuthenticationProvider.apple, .google], []] {
            session.currentSession = AuthSession(user: .stub(), providers: providers)

            service.recordActivity()

            XCTAssertEqual(store.activities.last, .init(user: .stub(), provider: nil), "\(providers)")
        }
        XCTAssertEqual(store.activities.count, 2)
    }

    func testHandleURL_isForwardedToGoogle() {
        let url = URL(string: "com.googleusercontent.apps.1:/oauth")!
        XCTAssertFalse(service.handle(url))
        google.handlesURL = true

        XCTAssertTrue(service.handle(url))

        XCTAssertEqual(google.handledURLs, [url, url])
        XCTAssertTrue(apple.handledURLs.isEmpty)
    }

    private func assertSignInThrows(
        _ expected: AuthenticationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await service.signIn(with: .google)
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AuthenticationError, expected, file: file, line: line)
        }
    }

    // MARK: - Sign-out

    func testSignOut_endsSessionThenGoogle() throws {
        prepareDeletion(providers: [.google])

        try service.signOut()

        XCTAssertEqual(log.calls, ["sessionSignOut", "googleSignOut"])
        XCTAssertNil(service.currentUser)
    }

    func testSignOut_failure_isMappedAndKeepsGoogleSession() {
        prepareDeletion(providers: [.google])
        session.signOutError = URLError(.notConnectedToInternet)

        XCTAssertThrowsError(try service.signOut()) {
            XCTAssertEqual($0 as? AuthenticationError, .network)
        }
        XCTAssertEqual(log.calls, ["sessionSignOut"])
    }

    // MARK: - Account deletion

    func testDeleteAccount_apple_runsStepsInOrder() async throws {
        prepareDeletion(providers: [.apple])

        try await service.deleteAccount()

        XCTAssertEqual(log.calls, [
            "appleCredential", "reauthenticate", "deleteDocument", "revokeAppleToken", "deleteUser",
            "googleSignOut"
        ])
        XCTAssertEqual(store.deletedUserIDs, ["user-1"])
        XCTAssertEqual(session.revokedCodes, ["code"])
        XCTAssertTrue(store.signIns.isEmpty)
    }

    func testDeleteAccount_google_disconnectsAndRevokesNothing() async throws {
        prepareDeletion(providers: [.google])

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(log.calls, [
            "googleSilent", "reauthenticate", "deleteDocument", "deleteUser",
            "googleDisconnect", "googleSignOut"
        ])
        XCTAssertEqual(session.reauthenticationCredentials, [silentCredential])
        XCTAssertEqual(google.requestCount, 0)
    }

    func testDeleteAccount_bothLinked_prefersAppleAndDisconnectsGoogle() async throws {
        prepareDeletion(providers: [.google, .apple])

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(log.calls, [
            "appleCredential", "reauthenticate", "deleteDocument", "revokeAppleToken", "deleteUser",
            "googleDisconnect", "googleSignOut"
        ])
        XCTAssertEqual(google.requestCount, 0)
        XCTAssertFalse(log.calls.contains("googleSilent"))
    }

    func testDeleteAccount_cancelled_stopsBeforeReauthentication() async {
        prepareDeletion(providers: [.apple])
        apple.result = .failure(CancellationError())

        await assertDeletionThrows(.cancelled)

        XCTAssertEqual(log.calls, ["appleCredential"])
    }

    // MARK: Google re-authentication

    func testDeleteAccount_noSavedSession_showsSheetWithGoogleEmailHint() async throws {
        prepareDeletion(providers: [.google], googleEmail: "ada@gmail.com")
        google.silentResult = .success(nil)

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(log.calls, [
            "googleSilent", "googleCredential", "reauthenticate", "deleteDocument", "deleteUser",
            "googleDisconnect", "googleSignOut"
        ])
        XCTAssertEqual(google.hints, ["ada@gmail.com"])
        XCTAssertEqual(session.reauthenticationCredentials, [googleCredential])
    }

    func testDeleteAccount_hint_fallsBackToUserEmail() async throws {
        prepareDeletion(providers: [.google])
        google.silentResult = .success(nil)

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(google.hints, ["ada@example.com"])
    }

    func testDeleteAccount_hint_isNilWithoutAnyEmail() async throws {
        prepareDeletion(providers: [.google])
        session.currentSession = AuthSession(user: .stub(email: nil), providers: [.google])
        google.silentResult = .success(nil)

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(google.hints, [String?.none])
    }

    func testDeleteAccount_savedSessionIsAnotherAccount_asksThroughTheSheet() async throws {
        prepareDeletion(providers: [.google], googleEmail: "ada@gmail.com")
        session.reauthenticationErrorQueue = [AuthenticationError.accountMismatch, nil]

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(log.calls, [
            "googleSilent", "reauthenticate", "googleCredential", "reauthenticate",
            "deleteDocument", "deleteUser", "googleDisconnect", "googleSignOut"
        ])
        XCTAssertEqual(session.reauthenticationCredentials, [silentCredential, googleCredential])
        XCTAssertEqual(google.hints, ["ada@gmail.com"])
    }

    func testDeleteAccount_wrongAccountInSheet_deletesNothing() async {
        prepareDeletion(providers: [.google])
        session.reauthenticationError = AuthenticationError.accountMismatch

        await assertDeletionThrows(.accountMismatch)

        XCTAssertEqual(log.calls, ["googleSilent", "reauthenticate", "googleCredential", "reauthenticate"])
        XCTAssertNotNil(service.currentUser)
    }

    func testDeleteAccount_sheetCancelled_deletesNothing() async {
        prepareDeletion(providers: [.google])
        google.silentResult = .success(nil)
        google.result = .failure(CancellationError())

        await assertDeletionThrows(.cancelled)

        XCTAssertEqual(log.calls, ["googleSilent", "googleCredential"])
    }

    func testDeleteAccount_silentStepFails_throwsWithoutSheet() async {
        let cases: [(any Error, AuthenticationError)] = [
            (AuthenticationError.network, .network),
            (AuthenticationError.cancelled, .cancelled),
            (URLError(.timedOut), .network)
        ]
        for (failure, expected) in cases {
            prepareDeletion(providers: [.google])
            google.silentResult = .failure(failure)
            log.calls = []

            await assertDeletionThrows(expected)

            XCTAssertEqual(log.calls, ["googleSilent"], "\(failure)")
        }
    }

    func testDeleteAccount_savedCredentialCheckFailsOnNetworkOrCancel_throwsWithoutSheet() async {
        let cases: [(any Error, AuthenticationError)] = [
            (URLError(.notConnectedToInternet), .network),
            (AuthenticationError.network, .network),
            (AuthenticationError.cancelled, .cancelled),
            (CancellationError(), .cancelled)
        ]
        for (failure, expected) in cases {
            prepareDeletion(providers: [.google])
            session.reauthenticationError = failure
            log.calls = []

            await assertDeletionThrows(expected)

            XCTAssertEqual(log.calls, ["googleSilent", "reauthenticate"], "\(failure)")
            XCTAssertTrue(google.hints.isEmpty, "\(failure)")
        }
    }

    func testDeleteAccount_savedCredentialRejectedForAnyOtherReason_asksThroughTheSheet() async throws {
        let failures: [any Error] = [
            AuthenticationError.unknown,
            AuthenticationError.notConfigured,
            AuthenticationError.accountExistsWithDifferentProvider,
            NSError(domain: "Some.domain", code: 1)
        ]
        for failure in failures {
            prepareDeletion(providers: [.google], googleEmail: "ada@gmail.com")
            session.reauthenticationErrorQueue = [failure, nil]
            log.calls = []

            try await deleteAndAwaitGoogleSignOut()

            XCTAssertEqual(log.calls, [
                "googleSilent", "reauthenticate", "googleCredential", "reauthenticate",
                "deleteDocument", "deleteUser", "googleDisconnect", "googleSignOut"
            ], "\(failure)")
            XCTAssertEqual(google.hints.last, "ada@gmail.com", "\(failure)")
        }
    }

    func testDeleteAccount_sheetCredentialAlsoRejected_deletesNothing() async {
        prepareDeletion(providers: [.google])
        session.reauthenticationError = AuthenticationError.unknown

        await assertDeletionThrows(.unknown)

        XCTAssertEqual(log.calls, ["googleSilent", "reauthenticate", "googleCredential", "reauthenticate"])
        XCTAssertNotNil(service.currentUser)
    }

    func testDeleteAccount_documentFailure_keepsAccount() async {
        prepareDeletion(providers: [.apple, .google])
        store.deletionError = AuthenticationError.network

        await assertDeletionThrows(.network)

        XCTAssertEqual(log.calls, ["appleCredential", "reauthenticate", "deleteDocument"])
        XCTAssertNotNil(service.currentUser)
    }

    func testDeleteAccount_userFailure_keepsGoogleSession() async {
        prepareDeletion(providers: [.google])
        session.deletionError = URLError(.timedOut)

        await assertDeletionThrows(.network)

        XCTAssertEqual(log.calls, ["googleSilent", "reauthenticate", "deleteDocument", "deleteUser"])
        XCTAssertNotNil(service.currentUser)
    }

    func testDeleteAccount_revocationFailure_stillDeletesUser() async throws {
        prepareDeletion(providers: [.apple])
        session.revocationError = URLError(.timedOut)

        try await service.deleteAccount()

        XCTAssertEqual(log.calls.suffix(3), ["revokeAppleToken", "deleteUser", "googleSignOut"])
    }

    func testDeleteAccount_appleWithoutCode_skipsRevocation() async throws {
        prepareDeletion(providers: [.apple])
        apple.result = .success(appleCredential)

        try await service.deleteAccount()

        XCTAssertTrue(session.revokedCodes.isEmpty)
        XCTAssertNil(service.currentUser)
    }

    func testDeleteAccount_disconnectFailure_stillSucceedsAndSignsOutGoogle() async throws {
        prepareDeletion(providers: [.google])
        google.disconnectError = URLError(.timedOut)

        try await deleteAndAwaitGoogleSignOut()

        XCTAssertEqual(log.calls.suffix(2), ["googleDisconnect", "googleSignOut"])
    }

    func testDeleteAccount_hangingDisconnect_doesNotBlockDeletion() async {
        prepareDeletion(providers: [.google])
        let disconnecting = expectation(description: "disconnect started")
        google.disconnectGate.onReached = { disconnecting.fulfill() }
        let returned = expectation(description: "deleteAccount returned")

        let deletion = Task {
            try await service.deleteAccount()
            returned.fulfill()
        }
        await fulfillment(of: [returned, disconnecting], timeout: 5)

        XCTAssertNil(service.currentUser)
        google.disconnectGate.open()
        _ = await deletion.result
    }

    func testDeleteAccount_deletesTheConfirmedUserEvenIfSessionChanges() async throws {
        prepareDeletion(providers: [.apple])
        let reached = expectation(description: "document deletion")
        store.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { try await service.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        session.currentSession = AuthSession(user: .stub(id: "user-2"), providers: [.apple])
        store.deletionGate.open()
        try await deletion.value

        XCTAssertEqual(store.deletedUserIDs, ["user-1"])
        XCTAssertEqual(session.deletedUserIDs, ["user-1"])
    }

    func testSignIn_whileDeleting_isCancelledWithoutOpeningAProvider() async throws {
        prepareDeletion(providers: [.apple])
        let reached = expectation(description: "document deletion")
        store.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { try await service.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        await assertSignInThrows(.cancelled)

        XCTAssertEqual(google.requestCount, 0)
        XCTAssertTrue(session.credentials.isEmpty)
        XCTAssertTrue(store.signIns.isEmpty)
        store.deletionGate.open()
        try await deletion.value
    }

    func testSignIn_whenDeletionStartsWhileSheetIsOpen_isCancelled() async throws {
        prepareDeletion(providers: [.apple])
        let sheet = expectation(description: "provider sheet")
        google.gate.onReached = { sheet.fulfill() }
        let signIn = Task { try await service.signIn(with: .google) }
        await fulfillment(of: [sheet], timeout: 5)
        let reached = expectation(description: "document deletion")
        store.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { try await service.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        google.gate.open()
        let result = await signIn.result

        XCTAssertThrowsError(try result.get()) {
            XCTAssertEqual($0 as? AuthenticationError, .cancelled)
        }
        XCTAssertTrue(session.credentials.isEmpty)
        XCTAssertTrue(store.signIns.isEmpty)
        store.deletionGate.open()
        try await deletion.value
    }

    func testDeleteAccount_signedOut_throwsUnknownAndDoesNothing() async {
        prepareDeletion(providers: [.apple])
        session.currentSession = nil

        await assertDeletionThrows(.unknown)

        XCTAssertTrue(log.calls.isEmpty)
    }

    func testDeleteAccount_noSupportedProvider_throwsUnknown() async {
        prepareDeletion(providers: [])

        await assertDeletionThrows(.unknown)

        XCTAssertTrue(log.calls.isEmpty)
    }

    func testWhileDeleting_otherCallsAreRefusedAndActivityIsNotRecorded() async throws {
        prepareDeletion(providers: [.google])
        let reached = expectation(description: "document deletion")
        store.deletionGate.onReached = { reached.fulfill() }
        let deletion = Task { try await service.deleteAccount() }
        await fulfillment(of: [reached], timeout: 5)

        await assertDeletionThrows(.cancelled)
        XCTAssertThrowsError(try service.signOut()) {
            XCTAssertEqual($0 as? AuthenticationError, .cancelled)
        }
        service.recordActivity()

        XCTAssertTrue(store.activities.isEmpty)
        XCTAssertEqual(log.calls, ["googleSilent", "reauthenticate", "deleteDocument"])
        store.deletionGate.open()
        try await deletion.value
        XCTAssertEqual(store.deletedUserIDs.count, 1)
    }

    func testAfterFailedDeletion_activityAndRetryWorkAgain() async throws {
        prepareDeletion(providers: [.google])
        store.deletionError = AuthenticationError.network
        await assertDeletionThrows(.network)

        service.recordActivity()

        XCTAssertEqual(store.activities.count, 1)
        store.deletionError = nil
        try await service.deleteAccount()
        XCTAssertNil(service.currentUser)
    }

    private func deleteAndAwaitGoogleSignOut() async throws {
        let signedOut = expectation(description: "Google signed out")
        google.onSignOut = { signedOut.fulfill() }
        try await service.deleteAccount()
        await fulfillment(of: [signedOut], timeout: 5)
    }

    private func prepareDeletion(providers: [AuthenticationProvider], googleEmail: String? = nil) {
        session.log = log
        store.log = log
        google.log = log
        google.name = "google"
        google.silentResult = .success(silentCredential)
        apple.log = log
        apple.name = "apple"
        apple.result = .success(.apple(idToken: "a-id", rawNonce: "nonce", fullName: nil, authorizationCode: "code"))
        session.currentSession = AuthSession(user: .stub(), providers: providers, googleEmail: googleEmail)
    }

    private func assertDeletionThrows(
        _ expected: AuthenticationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await service.deleteAccount()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AuthenticationError, expected, file: file, line: line)
        }
    }
}
