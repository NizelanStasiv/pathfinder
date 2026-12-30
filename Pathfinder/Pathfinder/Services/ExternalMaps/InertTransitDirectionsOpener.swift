//
//  InertTransitDirectionsOpener.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Stands in where another app must not be opened: unit test host and previews.
struct InertTransitDirectionsOpener: TransitDirectionsOpening {
    func openTransitDirections(to destination: GeoPoint) {}
}
