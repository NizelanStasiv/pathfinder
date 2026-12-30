//
//  RouteState+Announcement.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension RouteState {
    /// What VoiceOver says when a route arrives or fails, otherwise `nil`.
    var announcement: String? {
        announcement(now: .now)
    }

    func announcement(
        now: Date,
        locale: Locale = .current,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> String? {
        switch self {
        case .loaded(let route):
            let summary = String(
                localized: "\(route.mode.title) route. \(RouteFormatting.travelTime(route.duration, locale: locale))"
            )
            guard route.mode == .transit else { return summary }
            let transit = TransitPresentation(
                route: route,
                now: now,
                locale: locale,
                calendar: calendar,
                timeZone: timeZone
            )
            guard let departure = transit.departureTime, let arrival = transit.arrivalTime else {
                return summary
            }
            return String(localized: "\(summary). Departs \(departure), arrives \(arrival).")
        case .failed(let error):
            return error.message
        case .idle, .waitingForLocation, .loading:
            return nil
        }
    }
}
