//
//  RouteState.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

nonisolated enum RouteState: Equatable, Sendable {
    case idle
    /// A destination is set, but there is no origin yet.
    case waitingForLocation
    case loading
    case loaded(TravelRoute)
    case failed(RouteError)
}
