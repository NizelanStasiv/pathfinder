import AuthenticationServices
import FirebaseAuth
import FirebaseFirestore
import GoogleSignIn
import XCTest
@testable import Pathfinder

@MainActor
final class AuthenticationErrorTests: XCTestCase {

    private func error(_ domain: String, _ code: Int, underlying: NSError? = nil) -> NSError {
        NSError(domain: domain, code: code, userInfo: underlying.map { [NSUnderlyingErrorKey: $0] })
    }

    private func assert(
        _ expected: AuthenticationError,
        _ cases: [(String, Int)],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (domain, code) in cases {
            XCTAssertEqual(
                AuthenticationError(error(domain, code)), expected, "\(domain) \(code)", file: file, line: line
            )
        }
    }

    func testCancelledCodes() {
        assert(.cancelled, [
            (ASAuthorizationError.errorDomain, ASAuthorizationError.Code.canceled.rawValue),
            (kGIDSignInErrorDomain, GIDSignInError.Code.canceled.rawValue),
            (AuthErrorDomain, AuthErrorCode.webContextCancelled.rawValue),
            (NSURLErrorDomain, NSURLErrorCancelled)
        ])
    }

    func testNotConfiguredCodes() {
        assert(.notConfigured, [
            (AuthErrorDomain, AuthErrorCode.operationNotAllowed.rawValue),
            (AuthErrorDomain, AuthErrorCode.invalidAPIKey.rawValue),
            (AuthErrorDomain, AuthErrorCode.appNotAuthorized.rawValue)
        ])
    }

    func testNetworkCodes() {
        assert(.network, [
            (AuthErrorDomain, AuthErrorCode.networkError.rawValue),
            (NSURLErrorDomain, NSURLErrorNotConnectedToInternet),
            (NSURLErrorDomain, NSURLErrorTimedOut)
        ])
    }

    func testExistingAccountCodes() {
        assert(.accountExistsWithDifferentProvider, [
            (AuthErrorDomain, AuthErrorCode.accountExistsWithDifferentCredential.rawValue),
            (AuthErrorDomain, AuthErrorCode.emailAlreadyInUse.rawValue)
        ])
    }

    func testFirestoreConnectivityCodes_areNetwork() {
        assert(.network, [
            (FirestoreErrorDomain, FirestoreErrorCode.unavailable.rawValue),
            (FirestoreErrorDomain, FirestoreErrorCode.deadlineExceeded.rawValue)
        ])
        assert(.unknown, [(FirestoreErrorDomain, FirestoreErrorCode.permissionDenied.rawValue)])
    }

    func testUserMismatch_isAccountMismatch() {
        assert(.accountMismatch, [(AuthErrorDomain, AuthErrorCode.userMismatch.rawValue)])
    }

    func testMessages() {
        XCTAssertNil(AuthenticationError.cancelled.message)
        XCTAssertEqual(AuthenticationError.network.message, "Check your internet connection and try again.")
        XCTAssertEqual(AuthenticationError.notConfigured.message, "This sign-in method is not available yet.")
        XCTAssertEqual(
            AuthenticationError.accountExistsWithDifferentProvider.message,
            "An account with this email already exists. Use the other sign-in method."
        )
        XCTAssertEqual(AuthenticationError.accountMismatch.message, "Use the account you are signed in with.")
        XCTAssertEqual(AuthenticationError.unknown.message, "Something went wrong. Please try again.")
    }

    func testUnmappedErrors_areUnknown() {
        assert(.unknown, [
            (ASAuthorizationError.errorDomain, ASAuthorizationError.Code.unknown.rawValue),
            (kGIDSignInErrorDomain, GIDSignInError.Code.unknown.rawValue),
            (AuthErrorDomain, AuthErrorCode.internalError.rawValue),
            ("Some.domain", 1)
        ])
    }

    func testWrappedUnderlyingError_isInspected() {
        let offline = error(NSURLErrorDomain, NSURLErrorNotConnectedToInternet)
        let once = error(kGIDSignInErrorDomain, GIDSignInError.Code.unknown.rawValue, underlying: offline)
        let twice = error("Outer", 1, underlying: once)

        XCTAssertEqual(AuthenticationError(once), .network)
        XCTAssertEqual(AuthenticationError(twice), .network)
        XCTAssertEqual(AuthenticationError(error("Outer", 1, underlying: error("Inner", 2))), .unknown)
    }

    func testCancellationError_isCancelled() {
        XCTAssertEqual(AuthenticationError(CancellationError()), .cancelled)
    }

    func testAuthenticationError_passesThrough() {
        for value in [AuthenticationError.cancelled, .notConfigured, .network,
                      .accountExistsWithDifferentProvider, .accountMismatch, .unknown] {
            XCTAssertEqual(AuthenticationError(value), value)
        }
    }
}
