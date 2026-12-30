//
//  AuthenticationViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Observation

@Observable
final class AuthenticationViewModel {
    private(set) var model: AuthenticationModel
    /// `nil` while no sign-in is running.
    private(set) var signingInProvider: AuthenticationProvider?
    private(set) var errorMessage: String?

    private let authenticationService: any AuthenticationServicing

    var title: String {
        model.title
    }

    var description: String {
        model.description
    }

    var limitationsNote: String {
        model.limitationsNote
    }

    var isSigningIn: Bool {
        signingInProvider != nil
    }

    init(
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        model: AuthenticationModel = AuthenticationModel(
            title: String(localized: "Your paths, saved"),
            description: String(localized: "Sign in to look back at the history of your paths.")
        )
    ) {
        self.authenticationService = authenticationService
        self.model = model
    }

    /// Returns `true` when the user signed in. A call made while another
    /// sign-in is running does nothing.
    @discardableResult
    func signIn(with provider: AuthenticationProvider) async -> Bool {
        guard signingInProvider == nil else { return false }
        signingInProvider = provider
        errorMessage = nil
        defer { signingInProvider = nil }

        do {
            _ = try await authenticationService.signIn(with: provider)
            return true
        } catch {
            errorMessage = AuthenticationError(error).message
            return false
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
