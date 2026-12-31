//
//  RouteFormatting.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Synchronization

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

    /// Date and time, with "Today" and "Yesterday" where they apply.
    static func savedDate(
        _ date: Date,
        locale: Locale = .current,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let key = SavedDateKey(
            locale: locale,
            // The 24-hour setting changes it without changing the identifier.
            hourCycle: locale.hourCycle,
            calendar: calendar,
            timeZone: timeZone
        )
        return savedDateFormatter.withLock { cached in
            if let cached, cached.key == key {
                return cached.formatter.string(from: date)
            }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = timeZone
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            formatter.doesRelativeDateFormatting = true
            cached = (key, formatter)
            return formatter.string(from: date)
        }
    }

    private struct SavedDateKey: Equatable {
        let locale: Locale
        let hourCycle: Locale.HourCycle
        let calendar: Calendar
        let timeZone: TimeZone
    }

    /// The last one used: every row asks for the same settings.
    private static let savedDateFormatter = Mutex<(key: SavedDateKey, formatter: DateFormatter)?>(nil)

    static func distance(_ metres: Double, locale: Locale = .current) -> String {
        Measurement(value: metres, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road).locale(locale))
    }

    static func area(_ squareKilometres: Double, locale: Locale = .current) -> String {
        Measurement(value: squareKilometres, unit: UnitArea.squareKilometers)
            .formatted(.measurement(width: .abbreviated, usage: .general).locale(locale))
    }
}
