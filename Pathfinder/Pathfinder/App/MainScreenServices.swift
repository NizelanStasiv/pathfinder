//
//  MainScreenServices.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Which view draws the map. The placeholder never loads Mapbox.
nonisolated enum MapRendering: Equatable, Sendable {
    case mapbox
    case placeholder
}

/// What the main screen needs from the composition root. The defaults are inert.
struct MainScreenServices {
    var routeProvider: any RouteProviding = InertRouteProvider()
    var offlineMapProvider: any OfflineMapProviding = InertOfflineMapProvider()
    var locationProvider: any LocationProviding = InertLocationProvider()
    var transitDirectionsOpener: any TransitDirectionsOpening = InertTransitDirectionsOpener()
    var mapRendering: MapRendering = .placeholder
    var downloadKeepAlive: any DownloadKeepingAlive = InertDownloadKeepAlive()
    var routeHistoryStore: any RouteHistoryStoring = InertRouteHistoryStore()
    var routeHistoryPreferences = RouteHistoryPreferences()
    var mapboxTokens: any MapboxTokenProviding = InertMapboxTokenProvider()
}
