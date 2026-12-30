//
//  AppViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Observation

@Observable
final class AppViewModel {
    private(set) var currentFlow: AppFlow
    /// The tab that the tab bar starts on.
    private(set) var initialTab: MainTab = .main
    /// Where Back on the authentication screen returns to.
    private var authenticationOrigin: AppFlow = .onboarding

    init(initialFlow: AppFlow = .onboarding) {
        currentFlow = initialFlow
    }

    /// A user who is already signed in skips onboarding.
    convenience init(authenticationService: any AuthenticationServicing) {
        self.init(initialFlow: authenticationService.currentUser == nil ? .onboarding : .mainTabBar)
    }

    /// Also forgets where authentication was opened from, so that nothing
    /// carries over to a later visit.
    func show(_ flow: AppFlow) {
        currentFlow = flow
        initialTab = .main
        authenticationOrigin = .onboarding
    }

    func openAuthentication() {
        guard currentFlow != .authentication else { return }
        let origin = currentFlow
        show(.authentication)
        authenticationOrigin = origin
    }

    /// The tab bar is only left for authentication from the Account tab.
    func leaveAuthentication() {
        guard currentFlow == .authentication else { return }
        let origin = authenticationOrigin
        show(origin)
        if origin == .mainTabBar {
            initialTab = .account
        }
    }
}
