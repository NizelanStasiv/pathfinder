//
//  TransitLeg.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// One part of a public transport journey: a walk or a ride on one vehicle.
nonisolated struct TransitLeg: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case walk
        case bus
        case trolleybus
        case tram
        case subway
        case rail
        case ferry
        case other
    }

    let kind: Kind
    /// Route number or name, `nil` for walking.
    let lineName: String?
    let headsign: String?
    /// `nil` at the journey's own start and end.
    let fromName: String?
    let toName: String?
    let departure: Date
    let arrival: Date
    /// Seconds.
    let duration: TimeInterval
    /// Whether the times come from live data rather than the timetable.
    let isRealTime: Bool
    /// Empty when the service sends no usable line.
    let geometry: [GeoPoint]
    /// Zone of the leg's first stop, for showing `departure` in local time.
    var departureTimeZone: TimeZone? = nil
    /// Zone of the leg's last stop, for showing `arrival` in local time.
    var arrivalTimeZone: TimeZone? = nil
}
