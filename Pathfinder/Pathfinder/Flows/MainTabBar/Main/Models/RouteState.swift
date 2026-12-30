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
    /// Public transport for this trip needs a subscription. Nothing was requested.
    case transitLocked
    case loaded(TravelRoute)
    case failed(RouteError)
}
