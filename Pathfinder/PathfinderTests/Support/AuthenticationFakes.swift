import XCTest
@testable import Pathfinder

extension AuthenticatedUser {
    static func stub(
        id: String = "user-1",
        displayName: String? = "Ada",
        email: String? = "ada@example.com",
        photoURL: URL? = URL(string: "https://example.com/ada.png"),
        createdAt: Date? = Date(timeIntervalSince1970: 1_000)
    ) -> AuthenticatedUser {
        AuthenticatedUser(
            id: id, displayName: displayName, email: email, photoURL: photoURL, createdAt: createdAt
        )
    }
}

/// Calls of several fakes in the order they happened.
@MainActor
final class CallLog {
    var calls: [String] = []
}

/// Suspends the caller until `open()`, once `onReached` is set.
@MainActor
final class Gate {
    var onReached: (() -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    func pass() async {
        guard let onReached else { return }
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            onReached()
        }
    }

    func open() {
        let pending = continuation
        continuation = nil
        pending?.resume()
    }
}

@MainActor
final class FakeAuthenticationService: AuthenticationServicing {
    var currentUser: AuthenticatedUser?
    var result: Result<AuthenticatedUser, any Error> = .success(.stub())
    /// When set, `signIn` suspends until `complete()` is called.
    var onSignInStarted: (() -> Void)?
    private(set) var requestedProviders: [AuthenticationProvider] = []
    private var continuation: CheckedContinuation<Void, Never>?

    var signOutError: (any Error)?
    var deleteError: (any Error)?
    let deletionGate = Gate()
    private(set) var signOutCount = 0
    private(set) var deleteCount = 0

    init(currentUser: AuthenticatedUser? = nil) {
        self.currentUser = currentUser
    }

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        requestedProviders.append(provider)
        if let onSignInStarted {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                onSignInStarted()
            }
        }
        return try result.get()
    }

    func complete() {
        let pending = continuation
        continuation = nil
        pending?.resume()
    }

    func signOut() throws {
        signOutCount += 1
        if let signOutError { throw signOutError }
        currentUser = nil
    }

    func deleteAccount() async throws {
        deleteCount += 1
        await deletionGate.pass()
        if let deleteError { throw deleteError }
        currentUser = nil
    }

    func recordActivity() {}

    func handle(_ url: URL) -> Bool { false }
}

@MainActor
final class FakeSessionProvider: AuthSessionProviding {
    var currentSession: AuthSession?
    var result: Result<AuthSession, any Error> = .success(AuthSession(user: .stub(), providers: [.google]))
    private(set) var credentials: [ProviderCredential] = []

    var log = CallLog()
    var reauthenticationError: (any Error)?
    /// Used up first, one per call; `nil` lets that call succeed.
    var reauthenticationErrorQueue: [(any Error)?] = []
    var revocationError: (any Error)?
    var deletionError: (any Error)?
    var signOutError: (any Error)?
    private(set) var reauthenticationCredentials: [ProviderCredential] = []
    private(set) var revokedCodes: [String] = []

    func reauthenticate(with credential: ProviderCredential) async throws {
        log.calls.append("reauthenticate")
        reauthenticationCredentials.append(credential)
        if !reauthenticationErrorQueue.isEmpty {
            if let error = reauthenticationErrorQueue.removeFirst() { throw error }
            return
        }
        if let reauthenticationError { throw reauthenticationError }
    }

    func revokeAppleToken(authorizationCode: String) async throws {
        log.calls.append("revokeAppleToken")
        revokedCodes.append(authorizationCode)
        if let revocationError { throw revocationError }
    }

    private(set) var deletedUserIDs: [String] = []

    func deleteUser(id: String) async throws {
        log.calls.append("deleteUser")
        deletedUserIDs.append(id)
        if let deletionError { throw deletionError }
        currentSession = nil
    }

    func signOut() throws {
        log.calls.append("sessionSignOut")
        if let signOutError { throw signOutError }
        currentSession = nil
    }

    func signIn(with credential: ProviderCredential) async throws -> AuthSession {
        credentials.append(credential)
        return try result.get()
    }
}

@MainActor
final class FakeCredentialProvider: CredentialProviding, ReauthenticationCredentialProviding, URLHandling,
    ProviderSessionClearing {
    /// What the saved session yields; `nil` means there is none.
    var silentResult: Result<ProviderCredential?, any Error> = .success(nil)
    private(set) var hints: [String?] = []
    var result: Result<ProviderCredential, any Error>
    var handlesURL = false
    private(set) var requestCount = 0
    private(set) var handledURLs: [URL] = []

    var log = CallLog()
    var name = "provider"
    var disconnectError: (any Error)?
    let gate = Gate()
    let disconnectGate = Gate()
    var onSignOut: (() -> Void)?

    init(_ credential: ProviderCredential) {
        result = .success(credential)
    }

    func signOut() {
        log.calls.append("\(name)SignOut")
        onSignOut?()
    }

    func disconnect() async throws {
        log.calls.append("\(name)Disconnect")
        await disconnectGate.pass()
        if let disconnectError { throw disconnectError }
    }

    func silentCredential() async throws -> ProviderCredential? {
        log.calls.append("\(name)Silent")
        return try silentResult.get()
    }

    func credential(hint: String?) async throws -> ProviderCredential {
        hints.append(hint)
        return try await credential()
    }

    func credential() async throws -> ProviderCredential {
        requestCount += 1
        log.calls.append("\(name)Credential")
        await gate.pass()
        return try result.get()
    }

    func handle(_ url: URL) -> Bool {
        handledURLs.append(url)
        return handlesURL
    }
}

@MainActor
final class FakeUserStore: UserStoring {
    struct Write: Equatable {
        let user: AuthenticatedUser
        let provider: AuthenticationProvider?
    }

    private(set) var signIns: [Write] = []
    private(set) var activities: [Write] = []

    var log = CallLog()
    var deletionError: (any Error)?
    let deletionGate = Gate()
    private(set) var deletedUserIDs: [String] = []

    func delete(userID: String) async throws {
        log.calls.append("deleteDocument")
        deletedUserIDs.append(userID)
        await deletionGate.pass()
        if let deletionError { throw deletionError }
    }

    func saveSignIn(of user: AuthenticatedUser, provider: AuthenticationProvider) {
        signIns.append(Write(user: user, provider: provider))
    }

    func saveActivity(of user: AuthenticatedUser, provider: AuthenticationProvider?) {
        activities.append(Write(user: user, provider: provider))
    }
}
