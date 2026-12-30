//
//  RouteFormatting.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Locale-aware texts for the route panel and the offline maps list.
nonisolated enum RouteFormatting {
    /// Rounded to whole minutes, for example "About 1 hr, 5 min".
    static func travelTime(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        guard seconds.isFinite, seconds >= 60 else {
            return String(localized: "Less than 1 min")
        }
        let minutes = (seconds / 60).rounded()
        let time = Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
        return String(localized: "About \(time)")
    }

    static func distance(_ metres: Double, locale: Locale = .current) -> String {
        Measurement(value: metres, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road).locale(locale))
    }

    static func area(_ squareKilometres: Double, locale: Locale = .current) -> String {
        Measurement(value: squareKilometres, unit: UnitArea.squareKilometers)
            .formatted(.measurement(width: .abbreviated, usage: .general).locale(locale))
    }
}
