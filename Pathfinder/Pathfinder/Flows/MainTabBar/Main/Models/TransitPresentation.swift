//
//  TransitPresentation.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// The texts of a public transport journey, as seen at a given moment.
nonisolated struct TransitPresentation: Equatable, Sendable {
    struct Leg: Equatable, Identifiable, Sendable {
        /// Position in the journey.
        let id: Int
        let systemImages: [String]
        /// Line number, or the walking time. Shown next to the icon.
        let shortTitle: String
        /// For example "Bus 24" or "Walk, 5 min".
        let title: String
        /// "14:35 – 14:50"
        let times: String
        let stops: String
        /// `nil` when the service sends none.
        let headsign: String?
    }

    enum Departure: Equatable, Sendable {
        case now
        /// Holds the wait, for example "12 min".
        case later(String)
        case passed
    }

    let legs: [Leg]
    /// "14:35 – 15:20", with the day when it is not today. `nil` without times.
    let times: String?
    let departure: Departure?
    /// The journey's ends in local time, `nil` without them.
    let departureTime: String?
    let arrivalTime: String?
    /// `nil` when the journey has no ride.
    let transfers: String?
    /// No leg has live data.
    let isTimetableOnly: Bool
    /// The leg sequence as one VoiceOver sentence.
    let accessibilitySummary: String

    init(
        route: TravelRoute,
        now: Date,
        locale: Locale = .current,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) {
        // Each time is shown as the clocks at its stop show it. `timeZone` is
        // the device zone, used when the stop's zone is unknown.
        let time = { (date: Date, stopZone: TimeZone?) in
            let zone = stopZone ?? timeZone
            var calendar = calendar
            calendar.timeZone = zone
            let text = date.formatted(Date.FormatStyle(
                date: calendar.isDate(date, inSameDayAs: now) ? .omitted : .abbreviated,
                time: .shortened,
                locale: locale,
                calendar: calendar,
                timeZone: zone
            ))
            guard zone.secondsFromGMT(for: date) != timeZone.secondsFromGMT(for: date) else { return text }
            let label = date.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: zone)
                    .timeZone(.specificName(.short))
            )
            return "\(text) \(label)"
        }

        legs = route.legs.enumerated().map { index, leg in
            let length = Self.minutes(leg.duration, locale: locale)
            let line = leg.lineName.flatMap { $0.isEmpty ? nil : $0 }
            let title = if leg.kind == .walk {
                String(localized: "\(leg.kind.title), \(length)")
            } else if let line {
                "\(leg.kind.title) \(line)"
            } else {
                leg.kind.title
            }
            let from = leg.fromName ?? String(localized: "Start")
            let to = leg.toName ?? String(localized: "Destination")
            return Leg(
                id: index,
                systemImages: leg.kind.systemImages,
                shortTitle: leg.kind == .walk ? length : line ?? leg.kind.title,
                title: title,
                times: "\(time(leg.departure, leg.departureTimeZone)) – \(time(leg.arrival, leg.arrivalTimeZone))",
                stops: String(localized: "\(from) to \(to)"),
                headsign: leg.headsign.flatMap { $0.isEmpty ? nil : String(localized: "Toward \($0)") }
            )
        }

        departureTime = route.departure.map { time($0, route.legs.first?.departureTimeZone) }
        arrivalTime = route.arrival.map { time($0, route.legs.last?.arrivalTimeZone) }
        times = if let departureTime, let arrivalTime {
            "\(departureTime) – \(arrivalTime)"
        } else {
            nil
        }

        departure = route.departure.map { date in
            let wait = date.timeIntervalSince(now)
            if wait <= -60 { return .passed }
            if wait < 60 { return .now }
            // Rounded down, so that nobody is told there is more time than there is.
            return .later(Self.minutes((wait / 60).rounded(.down) * 60, locale: locale))
        }

        let rides = route.legs.count { $0.kind != .walk }
        transfers = switch rides {
        case 0: nil
        case 1: String(localized: "No transfers")
        case 2: String(localized: "1 transfer")
        default: String(localized: "\(rides - 1) transfers")
        }

        isTimetableOnly = !route.legs.isEmpty && route.legs.allSatisfy { !$0.isRealTime }
        accessibilitySummary = legs.map(\.title).joined(separator: String(localized: ", then "))
    }

    /// Whole minutes, at least one.
    private static func minutes(_ seconds: TimeInterval, locale: Locale) -> String {
        let minutes = seconds.isFinite ? max((seconds / 60).rounded(), 1) : 1
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }
}
