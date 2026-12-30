//
//  TransitousResponse.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// The part of a MOTIS 2 `plan` body that the app reads.
nonisolated struct TransitousResponse: Decodable, Sendable {
    /// Turns a malformed element into `nil` instead of failing the whole body.
    struct Lossy<Value: Decodable & Sendable>: Decodable, Sendable {
        let value: Value?

        init(from decoder: any Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    struct Itinerary: Decodable, Sendable {
        let startTime: Date
        let endTime: Date
        let transfers: Int?
        let legs: [Leg]
    }

    struct Leg: Decodable, Sendable {
        /// A string so that modes added later still decode.
        let mode: String
        /// GTFS route type.
        let routeType: Int?
        let from: Place
        let to: Place
        let startTime: Date
        let endTime: Date
        let duration: Double?
        let realTime: Bool?
        let cancelled: Bool?
        let routeShortName: String?
        let displayName: String?
        let headsign: String?
        let legGeometry: Geometry?
    }

    struct Place: Decodable, Sendable {
        let name: String?
        let cancelled: Bool?
        /// IANA identifier. Lossy: a bad value must not drop the itinerary.
        let tz: Lossy<String>?
    }

    struct Geometry: Decodable, Sendable {
        let points: String
        let precision: Int
    }

    let itineraries: [Lossy<Itinerary>]
}
