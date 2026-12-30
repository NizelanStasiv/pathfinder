//
//  RouteSegment.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// One line on the map. Segments are not connected to each other.
nonisolated struct RouteSegment: Equatable, Identifiable, Sendable {
    enum Style: Equatable, Sendable {
        /// A walking or driving route, or a ride on public transport.
        case solid
        /// The walking part of a public transport journey.
        case walk
    }

    /// Position in the journey.
    let id: Int
    let style: Style
    /// At least two points.
    let points: [GeoPoint]

    /// Transit is drawn leg by leg, so a leg without geometry leaves a gap
    /// instead of a straight jump.
    static func segments(of route: TravelRoute) -> [RouteSegment] {
        guard route.mode == .transit else {
            return route.geometry.count > 1 ? [RouteSegment(id: 0, style: .solid, points: route.geometry)] : []
        }
        return route.legs.enumerated().compactMap { index, leg in
            guard leg.geometry.count > 1 else { return nil }
            return RouteSegment(id: index, style: leg.kind == .walk ? .walk : .solid, points: leg.geometry)
        }
    }
}
