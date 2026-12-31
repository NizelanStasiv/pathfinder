//
//  MainTabBarView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct MainTabBarView: View {
    @State private var viewModel: MainTabBarViewModel

    private let mainScreenServices: MainScreenServices
    private let authenticationService: any AuthenticationServicing
    private let appearanceSettings: AppearanceSettings
    private let onSignedOut: () -> Void
    private let onLogin: () -> Void

    init(
        viewModel: MainTabBarViewModel = MainTabBarViewModel(),
        mainScreenServices: MainScreenServices = MainScreenServices(),
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        appearanceSettings: AppearanceSettings = AppearanceSettings(),
        onSignedOut: @escaping () -> Void = {},
        onLogin: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.mainScreenServices = mainScreenServices
        self.authenticationService = authenticationService
        self.appearanceSettings = appearanceSettings
        self.onSignedOut = onSignedOut
        self.onLogin = onLogin
    }

    var body: some View {
        TabView(selection: $viewModel.selectedTab) {
            ForEach(MainTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    content(for: tab)
                }
            }
        }
    }

    @ViewBuilder
    private func content(for tab: MainTab) -> some View {
        switch tab {
        case .main:
            MainView(
                viewModel: MainViewModel(
                    services: mainScreenServices,
                    currentUserID: { [authenticationService] in authenticationService.currentUser?.id }
                ),
                mapRendering: mainScreenServices.mapRendering,
                historyViewModel: RouteHistoryViewModel(
                    store: mainScreenServices.routeHistoryStore,
                    currentUserID: { [authenticationService] in authenticationService.currentUser?.id },
                    preferences: mainScreenServices.routeHistoryPreferences
                )
            )
        case .account:
            AccountView(
                viewModel: AccountViewModel(
                    authenticationService: authenticationService,
                    routeHistoryStore: mainScreenServices.routeHistoryStore
                ),
                onSignedOut: onSignedOut,
                onLogin: onLogin
            )
        case .settings:
            SettingsView(viewModel: SettingsViewModel(appearance: appearanceSettings))
        }
    }
}

#Preview {
    MainTabBarView()
}
