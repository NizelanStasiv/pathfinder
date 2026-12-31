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
    private let premiumStatus: PremiumStatus
    private let onSignedOut: () -> Void
    /// Gets the tab that sign-in was asked for on.
    private let onLogin: (MainTab) -> Void

    init(
        viewModel: MainTabBarViewModel = MainTabBarViewModel(),
        mainScreenServices: MainScreenServices = MainScreenServices(),
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        appearanceSettings: AppearanceSettings = AppearanceSettings(),
        premiumStatus: PremiumStatus = PremiumStatus(),
        onSignedOut: @escaping () -> Void = {},
        onLogin: @escaping (MainTab) -> Void = { _ in }
    ) {
        _viewModel = State(initialValue: viewModel)
        self.mainScreenServices = mainScreenServices
        self.authenticationService = authenticationService
        self.appearanceSettings = appearanceSettings
        self.premiumStatus = premiumStatus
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
        .modifier(PremiumRefresh(
            authenticationService: authenticationService,
            premiumStatus: premiumStatus
        ))
    }

    @ViewBuilder
    private func content(for tab: MainTab) -> some View {
        switch tab {
        case .main:
            MainView(
                viewModel: MainViewModel(
                    services: mainScreenServices,
                    currentUserID: { [authenticationService] in authenticationService.currentUser?.id },
                    historyLimit: { [premiumStatus] in await premiumStatus.confirmedHistoryLimit(for: $0) },
                    hasWorldwideTransit: { [authenticationService, premiumStatus] in
                        // A guest and a user of an unknown plan count as free.
                        guard let userID = authenticationService.currentUser?.id else { return false }
                        return premiumStatus.plan(for: userID) == .pro
                    }
                ),
                mapRendering: mainScreenServices.mapRendering,
                historyViewModel: RouteHistoryViewModel(
                    store: mainScreenServices.routeHistoryStore,
                    currentUserID: { [authenticationService] in authenticationService.currentUser?.id },
                    preferences: mainScreenServices.routeHistoryPreferences
                ),
                makeSubscriptionViewModel: { [authenticationService, premiumStatus] in
                    SubscriptionViewModel(
                        authenticationService: authenticationService,
                        premiumStatus: premiumStatus
                    )
                },
                onLogin: { onLogin(.main) }
            )
        case .account:
            AccountView(
                viewModel: AccountViewModel(
                    authenticationService: authenticationService,
                    routeHistoryStore: mainScreenServices.routeHistoryStore,
                    premiumStatus: premiumStatus
                ),
                onSignedOut: onSignedOut,
                onLogin: { onLogin(.account) }
            )
        case .settings:
            SettingsView(viewModel: SettingsViewModel(appearance: appearanceSettings))
        }
    }
}

/// Reads the plan of a signed-in user when the tab bar appears and whenever the
/// scene becomes active. The scene phase is read here, so that a change of it
/// does not rebuild the tabs.
private struct PremiumRefresh: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    let authenticationService: any AuthenticationServicing
    let premiumStatus: PremiumStatus

    func body(content: Content) -> some View {
        // `initial` covers the appearance, so no `onAppear` is needed.
        content.onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, let userID = authenticationService.currentUser?.id else { return }
            Task {
                // The store logs a failure, and the last known plan stays.
                _ = try? await premiumStatus.refresh(for: userID)
            }
        }
    }
}

#Preview {
    MainTabBarView()
}
