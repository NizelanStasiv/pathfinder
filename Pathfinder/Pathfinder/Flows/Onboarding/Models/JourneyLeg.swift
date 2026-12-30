//
//  JourneyLeg.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics
import Foundation

/// The screen area available to the journey, in view coordinates.
nonisolated struct JourneyViewport: Equatable {
    /// Size of the full-screen map.
    let size: CGSize
    /// Part of the map that is not covered by the headline or the buttons.
    let routableArea: CGRect
}

nonisolated extension JourneyViewport {
    /// Keeps the markers clear of the screen edges and the content.
    static let margin: CGFloat = 24
    /// A lower band between headline and buttons is too small to route in.
    static let minimumBandHeight: CGFloat = 100

    /// The viewport for a measured layout; the frames are in map view coordinates.
    /// The journey uses the band between headline and buttons. When large text
    /// leaves no usable band, it uses the whole map, which also makes the area
    /// independent of the scroll position. Returns `nil` until everything is measured.
    static func measured(mapSize: CGSize, headlineFrame: CGRect, buttonsFrame: CGRect) -> JourneyViewport? {
        guard mapSize.width > 0, mapSize.height > 0, !headlineFrame.isEmpty, !buttonsFrame.isEmpty else {
            return nil
        }
        let inset = CGRect(
            x: margin,
            y: margin,
            width: max(mapSize.width - 2 * margin, 0),
            height: max(mapSize.height - 2 * margin, 0)
        )
        let top = headlineFrame.maxY + margin
        let bottom = buttonsFrame.minY - margin
        guard bottom - top >= minimumBandHeight else {
            return JourneyViewport(size: mapSize, routableArea: inset)
        }
        return JourneyViewport(
            size: mapSize,
            routableArea: CGRect(x: inset.minX, y: top, width: inset.width, height: bottom - top)
        )
    }
}

/// One trip between two points, with its timing.
nonisolated struct JourneyLeg: Equatable, Identifiable {
    static let departureDelay: TimeInterval = 0.7
    static let arrivalPause: TimeInterval = 0.4
    /// Map units per second.
    static let speed: CGFloat = 150
    static let travelDurationRange: ClosedRange<TimeInterval> = 1.4...7

    let id: Int
    let route: Route
    let startDate: Date

    /// The same leg, starting `interval` later.
    func delayed(by interval: TimeInterval) -> JourneyLeg {
        JourneyLeg(id: id, route: route, startDate: startDate.addingTimeInterval(interval))
    }

    var travelDuration: TimeInterval {
        let duration = TimeInterval(route.length / Self.speed)
        return min(max(duration, Self.travelDurationRange.lowerBound), Self.travelDurationRange.upperBound)
    }

    var totalDuration: TimeInterval {
        Self.departureDelay + travelDuration + Self.arrivalPause
    }

    /// Eased share of the route that has been travelled, from 0 to 1.
    func travelProgress(at date: Date) -> Double {
        let elapsed = date.timeIntervalSince(startDate) - Self.departureDelay
        let t = min(max(elapsed / travelDuration, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// How much of the preceding leg has been erased, from 0 to 1.
    func previousLegErasure(at date: Date) -> Double {
        min(max(date.timeIntervalSince(startDate) / Self.departureDelay, 0), 1)
    }
}
