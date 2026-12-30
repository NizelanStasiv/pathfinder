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
    /// The tab to return to, when authentication was opened from the tab bar.
    private var authenticationOriginTab: MainTab = .account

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
        authenticationOriginTab = .account
    }

    func openAuthentication() {
        openAuthentication(from: .account)
    }

    /// `tab` matters only when the tab bar is shown.
    func openAuthentication(from tab: MainTab) {
        guard currentFlow != .authentication else { return }
        let origin = currentFlow
        show(.authentication)
        authenticationOrigin = origin
        authenticationOriginTab = tab
    }

    /// The tab bar is left for authentication from the Account or the Main tab.
    func leaveAuthentication() {
        guard currentFlow == .authentication else { return }
        let origin = authenticationOrigin
        let tab = authenticationOriginTab
        show(origin)
        if origin == .mainTabBar {
            initialTab = tab
        }
    }
}
