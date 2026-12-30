//
//  PathfinderApp.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

@main
struct PathfinderApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let dependencies = AppDependencies.make()

    var body: some Scene {
        WindowGroup {
            AppRootView(
                authenticationService: dependencies.authenticationService,
                mainScreenServices: dependencies.mainScreenServices,
                appearanceSettings: dependencies.appearanceSettings,
                premiumStatus: dependencies.premiumStatus
            )
                .onOpenURL { url in
                    _ = dependencies.authenticationService.handle(url)
                }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                dependencies.authenticationService.recordActivity()
            }
        }
    }
}
