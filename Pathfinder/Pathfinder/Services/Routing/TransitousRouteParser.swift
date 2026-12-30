//
//  TransitousRouteParser.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Chooses an itinerary from a `plan` body and converts it to a `TravelRoute`.
nonisolated enum TransitousRouteParser {
    private static let maximumBytes = 5_000_000
    private static let maximumItineraries = 30
    private static let maximumLegs = 40
    private static let maximumPointsPerLeg = 50_000
    private static let maximumDuration: TimeInterval = 7 * 24 * 60 * 60
    private static let maximumTextLength = 100

    /// Modes that are not a ride on public transport.
    private static let streetModes: Set<String> = [
        "WALK", "BIKE", "CAR", "CAR_PARKING", "CAR_DROPOFF", "RENTAL"
    ]

    /// Every thrown error is a `RouteError`.
    static func route(from data: Data) throws -> TravelRoute {
        guard data.count <= maximumBytes else { throw RouteError.unknown }
        // Points that are too close together get an empty or plain text body.
        let firstCharacter = data.first { !Character(UnicodeScalar($0)).isWhitespace }
        guard firstCharacter == UInt8(ascii: "{") else { throw RouteError.transitUnavailable }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try date(from: $0) }
        guard let body = try? decoder.decode(TransitousResponse.self, from: data) else {
            throw RouteError.unknown
        }

        let best = body.itineraries
            .prefix(maximumItineraries)
            .compactMap(\.value)
            .filter(isUsable)
            // The start times are swapped on purpose: leaving later wins a tie.
            .min { ($0.endTime, $0.transfers ?? .max, $1.startTime) < ($1.endTime, $1.transfers ?? .max, $0.startTime) }
        guard let best else { throw RouteError.transitUnavailable }

        let legs = best.legs.map(leg)
        return TravelRoute(
            mode: .transit,
            geometry: joined(legs.map(\.geometry)),
            duration: best.endTime.timeIntervalSince(best.startTime),
            distance: nil,
            legs: legs,
            departure: best.startTime,
            arrival: best.endTime
        )
    }

    /// ISO 8601 with or without fractional seconds. Format styles are values,
    /// so there is no formatter to share between threads.
    private static func date(from decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        if let date = try? Date.ISO8601FormatStyle().parse(value) {
            return date
        }
        return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value)
    }

    /// A walk on its own is not public transport, so it does not qualify.
    private static func isUsable(_ itinerary: TransitousResponse.Itinerary) -> Bool {
        let duration = itinerary.endTime.timeIntervalSince(itinerary.startTime)
        return duration > 0 && duration <= maximumDuration
            && itinerary.legs.count <= maximumLegs
            && itinerary.legs.contains { !streetModes.contains($0.mode) }
            && itinerary.legs.allSatisfy { leg in
                leg.cancelled != true && leg.from.cancelled != true && leg.to.cancelled != true
                    && leg.endTime >= leg.startTime
            }
    }

    private static func leg(_ leg: TransitousResponse.Leg) -> TransitLeg {
        let kind = kind(mode: leg.mode, routeType: leg.routeType)
        let geometry = leg.legGeometry.flatMap {
            EncodedPolyline.decode($0.points, precision: $0.precision, maximumPoints: maximumPointsPerLeg)
        }
        let isRide = !streetModes.contains(leg.mode)
        let elapsed = leg.endTime.timeIntervalSince(leg.startTime)

        return TransitLeg(
            kind: kind,
            lineName: isRide ? text(leg.displayName) ?? text(leg.routeShortName) : nil,
            headsign: isRide ? text(leg.headsign) : nil,
            fromName: placeName(leg.from.name),
            toName: placeName(leg.to.name),
            departure: leg.startTime,
            arrival: leg.endTime,
            duration: leg.duration.flatMap { (0...maximumDuration).contains($0) ? $0 : nil } ?? elapsed,
            isRealTime: leg.realTime ?? false,
            geometry: geometry ?? [],
            departureTimeZone: timeZone(leg.from),
            arrivalTimeZone: timeZone(leg.to)
        )
    }

    private static func timeZone(_ place: TransitousResponse.Place) -> TimeZone? {
        place.tz?.value.flatMap { TimeZone(identifier: $0) }
    }

    private static func kind(mode: String, routeType: Int?) -> TransitLeg.Kind {
        // GTFS marks trolleybuses with 11, or 800 in the extended types.
        if !streetModes.contains(mode), routeType == 11 || routeType == 800 {
            return .trolleybus
        }
        switch mode {
        case "WALK": return .walk
        case "BUS", "COACH": return .bus
        case "TRAM": return .tram
        case "SUBWAY": return .subway
        case "FERRY": return .ferry
        case "RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_FAST_RAIL",
             "REGIONAL_RAIL", "SUBURBAN", "METRO":
            return .rail
        default: return .other
        }
    }

    private static func text(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return String(value.prefix(maximumTextLength))
    }

    /// The service names the requested points `START` and `END`.
    private static func placeName(_ value: String?) -> String? {
        value == "START" || value == "END" ? nil : text(value)
    }

    /// Drops the point that two neighbouring legs share.
    private static func joined(_ lines: [[GeoPoint]]) -> [GeoPoint] {
        lines.reduce(into: []) { result, line in
            result += line.first == result.last ? line.dropFirst() : line[...]
        }
    }
}
