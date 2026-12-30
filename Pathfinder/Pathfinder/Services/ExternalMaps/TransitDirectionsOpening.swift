//
//  TransitDirectionsOpening.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

protocol TransitDirectionsOpening {
    /// Shows public transport directions from the current location.
    func openTransitDirections(to destination: GeoPoint)
}
