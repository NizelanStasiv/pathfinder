//
//  AppRootView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct AppRootView: View {
    @State private var viewModel: AppViewModel

    private let authenticationService: any AuthenticationServicing
    private let mainScreenServices: MainScreenServices
    private let appearanceSettings: AppearanceSettings
    private let premiumStatus: PremiumStatus

    init(
        viewModel: AppViewModel? = nil,
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        mainScreenServices: MainScreenServices = MainScreenServices(),
        appearanceSettings: AppearanceSettings = AppearanceSettings(),
        premiumStatus: PremiumStatus = PremiumStatus()
    ) {
        // State keeps the first view model, so a later init cannot reset the flow.
        _viewModel = State(
            initialValue: viewModel ?? AppViewModel(authenticationService: authenticationService)
        )
        self.authenticationService = authenticationService
        self.mainScreenServices = mainScreenServices
        self.appearanceSettings = appearanceSettings
        self.premiumStatus = premiumStatus
    }

    var body: some View {
        switch viewModel.currentFlow {
        case .onboarding:
            OnboardingView(
                onLogin: { viewModel.openAuthentication() },
                onContinueAsGuest: { viewModel.show(.mainTabBar) }
            )
        case .authentication:
            AuthenticationView(
                viewModel: AuthenticationViewModel(authenticationService: authenticationService),
                onSignedIn: { viewModel.show(.mainTabBar) },
                onBack: { viewModel.leaveAuthentication() }
            )
        case .mainTabBar:
            MainTabBarView(
                viewModel: MainTabBarViewModel(selectedTab: viewModel.initialTab),
                mainScreenServices: mainScreenServices,
                authenticationService: authenticationService,
                appearanceSettings: appearanceSettings,
                premiumStatus: premiumStatus,
                onSignedOut: { viewModel.show(.onboarding) },
                onLogin: { viewModel.openAuthentication(from: $0) }
            )
            // Only here: onboarding and authentication are always light.
            .modifier(PreferredAppearance(settings: appearanceSettings))
        }
    }
}

/// Reads the settings here, so that a change does not rebuild the root view.
private struct PreferredAppearance: ViewModifier {
    let settings: AppearanceSettings

    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.preferredColorScheme)
    }
}

#Preview {
    AppRootView()
}
