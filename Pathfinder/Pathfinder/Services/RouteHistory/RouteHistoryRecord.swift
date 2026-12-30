//
//  RouteHistoryRecord.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// One saved route as written to disk, apart from the domain models so that
/// renaming those cannot break stored files. Keys and the string values of
/// `mode` and `kind` are persisted: only add new optional keys, or raise
/// `currentSchemaVersion` and keep reading the older files.
nonisolated struct RouteHistoryRecord: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    struct Point: Codable, Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    struct Leg: Codable, Equatable, Sendable {
        let kind: String
        let lineName: String?
        let headsign: String?
        let fromName: String?
        let toName: String?
        let departure: Date
        let arrival: Date
        let duration: TimeInterval
        let isRealTime: Bool
        let geometry: [Point]
        /// `TimeZone` identifiers.
        let departureTimeZone: String?
        let arrivalTimeZone: String?
    }

    let schemaVersion: Int
    let id: UUID
    let savedAt: Date
    let destination: Point
    let mode: String
    let geometry: [Point]
    let duration: TimeInterval
    let distance: Double?
    let departure: Date?
    let arrival: Date?
    let legs: [Leg]
}

nonisolated extension RouteHistoryRecord {
    init(route: TravelRoute, id: UUID, destination: GeoPoint, savedAt: Date) {
        self.init(
            schemaVersion: Self.currentSchemaVersion,
            id: id,
            savedAt: savedAt,
            destination: Point(destination),
            mode: Self.storedValue(of: route.mode),
            geometry: route.geometry.map(Point.init),
            duration: route.duration,
            distance: route.distance,
            departure: route.departure,
            arrival: route.arrival,
            legs: route.legs.map(Leg.init)
        )
    }

    static func storedValue(of mode: TravelMode) -> String {
        switch mode {
        case .walking: "walking"
        case .driving: "driving"
        case .transit: "transit"
        }
    }

    static func storedValue(of kind: TransitLeg.Kind) -> String {
        switch kind {
        case .walk: "walk"
        case .bus: "bus"
        case .trolleybus: "trolleybus"
        case .tram: "tram"
        case .subway: "subway"
        case .rail: "rail"
        case .ferry: "ferry"
        case .other: "other"
        }
    }
}

nonisolated extension RouteHistoryRecord.Point {
    init(_ point: GeoPoint) {
        self.init(latitude: point.latitude, longitude: point.longitude)
    }
}

nonisolated extension RouteHistoryRecord.Leg {
    init(_ leg: TransitLeg) {
        self.init(
            kind: RouteHistoryRecord.storedValue(of: leg.kind),
            lineName: leg.lineName,
            headsign: leg.headsign,
            fromName: leg.fromName,
            toName: leg.toName,
            departure: leg.departure,
            arrival: leg.arrival,
            duration: leg.duration,
            isRealTime: leg.isRealTime,
            geometry: leg.geometry.map(RouteHistoryRecord.Point.init),
            departureTimeZone: leg.departureTimeZone?.identifier,
            arrivalTimeZone: leg.arrivalTimeZone?.identifier
        )
    }
}
