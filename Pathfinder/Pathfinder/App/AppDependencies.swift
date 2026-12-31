//
//  AppDependencies.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import FirebaseCore
import Foundation

/// Services created at the composition root.
struct AppDependencies {
    let authenticationService: any AuthenticationServicing
    let routeProvider: any RouteProviding
    let offlineMapProvider: any OfflineMapProviding
    let locationProvider: any LocationProviding
    let transitDirectionsOpener: any TransitDirectionsOpening
    let mapRendering: MapRendering
    var downloadKeepAlive: any DownloadKeepingAlive = InertDownloadKeepAlive()
    var routeHistoryStore: any RouteHistoryStoring = InertRouteHistoryStore()
    var appearanceSettings = AppearanceSettings()
    var premiumStatus = PremiumStatus()
    var routeHistoryPreferences = RouteHistoryPreferences()

    var mainScreenServices: MainScreenServices {
        MainScreenServices(
            routeProvider: routeProvider,
            offlineMapProvider: offlineMapProvider,
            locationProvider: locationProvider,
            transitDirectionsOpener: transitDirectionsOpener,
            mapRendering: mapRendering,
            downloadKeepAlive: downloadKeepAlive,
            routeHistoryStore: routeHistoryStore,
            routeHistoryPreferences: routeHistoryPreferences
        )
    }

    /// Call once per process: it configures Firebase.
    static func make(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> AppDependencies {
        // UI tests launch the app as a separate process and opt in by argument.
        #if DEBUG
        let requestsInertServices = arguments.contains("-useInertServices")
        #else
        let requestsInertServices = false
        #endif

        #if DEBUG
        if requestsInertServices, arguments.contains("-useSampleHistory") {
            return sample(
                showsMap: arguments.contains("-useMapboxMap"),
                isUndecided: arguments.contains("-undecidedHistory")
            )
        }
        #endif

        // Tests and previews must never reach the production project.
        guard !requestsInertServices,
              environment["XCTestConfigurationFilePath"] == nil,
              environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
        else {
            return AppDependencies(
                authenticationService: InertAuthenticationService(),
                routeProvider: InertRouteProvider(),
                offlineMapProvider: InertOfflineMapProvider(),
                locationProvider: InertLocationProvider(),
                transitDirectionsOpener: InertTransitDirectionsOpener(),
                mapRendering: .placeholder,
                downloadKeepAlive: InertDownloadKeepAlive(),
                routeHistoryStore: InertRouteHistoryStore(),
                // In memory, so that runs do not affect each other.
                appearanceSettings: AppearanceSettings(),
                premiumStatus: PremiumStatus()
            )
        }

        FirebaseApp.configure()

        return AppDependencies(
            authenticationService: FirebaseAuthenticationService(
                session: FirebaseAuthSessionProvider(),
                google: GoogleCredentialProvider(clientID: FirebaseApp.app()?.options.clientID),
                userStore: FirestoreUserStore()
            ),
            routeProvider: RouteProvider(
                directions: MapboxDirectionsProvider(),
                transit: TransitousDirectionsProvider()
            ),
            offlineMapProvider: MapboxOfflineMapProvider(),
            locationProvider: CoreLocationProvider(),
            transitDirectionsOpener: AppleMapsTransitDirectionsOpener(),
            mapRendering: .mapbox,
            downloadKeepAlive: UIKitDownloadKeepAlive(),
            routeHistoryStore: FirestoreRouteHistoryStore(),
            appearanceSettings: AppearanceSettings(defaults: .standard),
            premiumStatus: PremiumStatus(store: FirestorePremiumStore(), defaults: .standard),
            routeHistoryPreferences: RouteHistoryPreferences(defaults: .standard)
        )
    }
}
