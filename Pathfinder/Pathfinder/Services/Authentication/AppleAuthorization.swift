//
//  AppleAuthorization.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import AuthenticationServices

/// One Sign in with Apple request. Use each instance once.
final class AppleAuthorization: NSObject {
    private let anchor: ASPresentationAnchor
    private let rawNonce = AuthenticationNonce.random()
    private var controller: ASAuthorizationController?
    private var continuation: CheckedContinuation<ProviderCredential, any Error>?

    init(anchor: ASPresentationAnchor) {
        self.anchor = anchor
    }

    func perform() async throws -> ProviderCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = AuthenticationNonce.sha256(rawNonce)

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private func finish(with result: Result<ProviderCredential, any Error>) {
        // Clearing first guarantees a single resume.
        let continuation = continuation
        self.continuation = nil
        controller = nil
        continuation?.resume(with: result)
    }
}

extension AppleAuthorization: ASAuthorizationControllerDelegate {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken,
              let idToken = String(data: token, encoding: .utf8)
        else {
            finish(with: .failure(AuthenticationError.unknown))
            return
        }
        finish(with: .success(.apple(
            idToken: idToken,
            rawNonce: rawNonce,
            fullName: credential.fullName,
            authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        )))
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: any Error
    ) {
        finish(with: .failure(error))
    }
}

extension AppleAuthorization: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        anchor
    }
}
