import XCTest
@testable import Pathfinder

@MainActor
final class AuthenticationViewModelTests: XCTestCase {

    private let messages: [(AuthenticationError, String)] = [
        (.network, "Check your internet connection and try again."),
        (.notConfigured, "This sign-in method is not available yet."),
        (.accountExistsWithDifferentProvider,
         "An account with this email already exists. Use the other sign-in method."),
        (.accountMismatch, "Use the account you are signed in with."),
        (.unknown, "Something went wrong. Please try again.")
    ]

    func testInit_withoutArguments_usesDefaultTextsAndIsIdle() {
        let viewModel = AuthenticationViewModel()

        XCTAssertEqual(viewModel.title, "Your paths, saved")
        XCTAssertEqual(viewModel.description, "Sign in to look back at the history of your paths.")
        XCTAssertNil(viewModel.signingInProvider)
        XCTAssertFalse(viewModel.isSigningIn)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testInit_withModel_exposesInjectedTexts() {
        let model = AuthenticationModel(title: "Injected title", description: "Injected description")

        let viewModel = AuthenticationViewModel(model: model)

        XCTAssertEqual(viewModel.model, model)
        XCTAssertEqual(viewModel.title, "Injected title")
        XCTAssertEqual(viewModel.description, "Injected description")
    }

    func testLimitationsNote_defaultAndInjected() {
        XCTAssertEqual(
            AuthenticationViewModel().limitationsNote,
            "Without signing in, some features do not work, such as saving your path history."
        )
        let model = AuthenticationModel(title: "t", description: "d", limitationsNote: "Injected note")

        XCTAssertEqual(AuthenticationViewModel(model: model).limitationsNote, "Injected note")
    }

    func testSignIn_success_returnsTrueAndUsesProvider() async {
        for provider in AuthenticationProvider.allCases {
            let service = FakeAuthenticationService()
            let viewModel = AuthenticationViewModel(authenticationService: service)

            let signedIn = await viewModel.signIn(with: provider)

            XCTAssertTrue(signedIn)
            XCTAssertEqual(service.requestedProviders, [provider])
            XCTAssertNil(viewModel.errorMessage)
            XCTAssertNil(viewModel.signingInProvider)
        }
    }

    func testSignIn_failure_returnsFalseWithMessageForEveryError() async {
        for (error, message) in messages {
            let service = FakeAuthenticationService()
            service.result = .failure(error)
            let viewModel = AuthenticationViewModel(authenticationService: service)

            let signedIn = await viewModel.signIn(with: .google)

            XCTAssertFalse(signedIn, "\(error)")
            XCTAssertEqual(viewModel.errorMessage, message, "\(error)")
            XCTAssertFalse(viewModel.isSigningIn, "\(error)")
        }
    }

    func testSignIn_rawSystemError_isMappedToItsMessage() async {
        let service = FakeAuthenticationService()
        service.result = .failure(URLError(.notConnectedToInternet))
        let viewModel = AuthenticationViewModel(authenticationService: service)

        await viewModel.signIn(with: .apple)

        XCTAssertEqual(viewModel.errorMessage, "Check your internet connection and try again.")
    }

    func testSignIn_cancelled_isSilent() async {
        for error in [AuthenticationError.cancelled as any Error, CancellationError()] {
            let service = FakeAuthenticationService()
            service.result = .failure(error)
            let viewModel = AuthenticationViewModel(authenticationService: service)

            let signedIn = await viewModel.signIn(with: .apple)

            XCTAssertFalse(signedIn)
            XCTAssertNil(viewModel.errorMessage)
            XCTAssertFalse(viewModel.isSigningIn)
        }
    }

    func testSignIn_retry_clearsOldErrorBeforeTheServiceAnswers() async {
        let service = FakeAuthenticationService()
        service.result = .failure(AuthenticationError.network)
        let viewModel = AuthenticationViewModel(authenticationService: service)
        await viewModel.signIn(with: .google)
        XCTAssertNotNil(viewModel.errorMessage)
        service.result = .success(.stub())
        let started = expectation(description: "sign-in started")
        service.onSignInStarted = { started.fulfill() }

        let retry = Task { await viewModel.signIn(with: .google) }
        await fulfillment(of: [started], timeout: 5)

        XCTAssertNil(viewModel.errorMessage)
        service.complete()
        let signedIn = await retry.value
        XCTAssertTrue(signedIn)
    }

    func testSignIn_whileRunning_exposesProgressAndIgnoresSecondCall() async {
        let service = FakeAuthenticationService()
        let viewModel = AuthenticationViewModel(authenticationService: service)
        let started = expectation(description: "sign-in started")
        service.onSignInStarted = { started.fulfill() }
        let first = Task { await viewModel.signIn(with: .apple) }
        await fulfillment(of: [started], timeout: 5)
        XCTAssertEqual(viewModel.signingInProvider, .apple)
        XCTAssertTrue(viewModel.isSigningIn)

        // A second call that reached the service would suspend and never return.
        service.onSignInStarted = nil
        let second = await viewModel.signIn(with: .google)

        XCTAssertFalse(second)
        XCTAssertEqual(service.requestedProviders, [.apple])
        XCTAssertEqual(viewModel.signingInProvider, .apple)
        service.complete()
        let firstResult = await first.value
        XCTAssertTrue(firstResult)
        XCTAssertFalse(viewModel.isSigningIn)
    }

    func testDismissError_clearsMessage() async {
        let viewModel = AuthenticationViewModel()
        await viewModel.signIn(with: .google)
        XCTAssertNotNil(viewModel.errorMessage)

        viewModel.dismissError()

        XCTAssertNil(viewModel.errorMessage)
    }
}
