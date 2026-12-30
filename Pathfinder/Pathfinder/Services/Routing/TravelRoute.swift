//
//  TravelRoute.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated struct TravelRoute: Equatable, Sendable {
    let mode: TravelMode
    /// The whole line. For transit it is the leg lines joined together.
    let geometry: [GeoPoint]
    /// Seconds spent travelling. For transit it starts at `departure`, so any
    /// waiting before that is not included.
    let duration: TimeInterval
    /// Metres.
    let distance: Double?
    /// Transit only, in travel order.
    let legs: [TransitLeg]
    /// Transit only.
    let departure: Date?
    let arrival: Date?

    init(
        mode: TravelMode,
        geometry: [GeoPoint],
        duration: TimeInterval,
        distance: Double?,
        legs: [TransitLeg] = [],
        departure: Date? = nil,
        arrival: Date? = nil
    ) {
        self.mode = mode
        self.geometry = geometry
        self.duration = duration
        self.distance = distance
        self.legs = legs
        self.departure = departure
        self.arrival = arrival
    }
}
