//
//  RouteState+Announcement.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension RouteState {
    /// Shown and announced for `transitLocked`.
    static var transitLockedMessage: String {
        String(localized: """
            Free public transport routes cover \(FreeTransitCity.kyiv.name) and \(FreeTransitCity.newYork.name). \
            Pathfinder Pro adds other cities worldwide, where public transport data is available.
            """)
    }

    /// What VoiceOver says when a route arrives, fails or is locked, otherwise `nil`.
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
        case .transitLocked:
            return Self.transitLockedMessage
        case .idle, .waitingForLocation, .loading:
            return nil
        }
    }
}
