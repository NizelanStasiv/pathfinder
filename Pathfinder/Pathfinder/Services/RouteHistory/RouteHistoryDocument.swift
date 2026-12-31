//
//  RouteHistoryDocument.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import FirebaseFirestore
import Foundation

/// Fields of `users/{uid}/paths/{pathId}`. Keep in sync with `firestore.rules`.
/// Keys and the string values of `mode` and `kind` are persisted: only add new
/// optional keys, or raise `schemaVersion` and keep reading the older documents.
/// Lines are encoded polylines with `polylinePrecision`.
nonisolated enum RouteHistoryDocument {
    static let subcollection = "paths"
    static let schemaVersion = 1
    /// About 0.1 m. Part of schema version 1.
    static let polylinePrecision = 6
    /// Leaves headroom below Firestore's 1 MiB limit per document.
    static let maximumSize = 900_000
    static let maximumLegs = 40
    static let maximumTextLength = 200
    private static let maximumPoints = 500_000
    private static let maximumStride = 1_024

    // MARK: - Writing

    /// A route too large for one document keeps every 2nd, 4th, ... point of
    /// each line, always with both ends.
    static func fields(
        for route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        userID: String
    ) throws -> [String: Any] {
        guard destination.isValid, route.duration.isFinite, route.legs.count <= maximumLegs else {
            throw RouteHistoryError.failed
        }
        let path = [UserDocument.collection, userID, subcollection, id.uuidString]
        var step = 1
        while step <= maximumStride {
            var fields = fields(for: route, destination: destination, step: step)
            // A placeholder: every number has the same size.
            fields["sizeInBytes"] = 0
            let size = estimatedSize(of: fields, path: path)
            if size <= maximumSize {
                fields["sizeInBytes"] = size
                return fields
            }
            step *= 2
        }
        throw RouteHistoryError.failed
    }

    /// The stored size of a document by Firestore's size rules: the name, plus
    /// each field's name and value, plus 32 bytes. Index entries are not counted.
    static func estimatedSize(of fields: [String: Any], path: [String]) -> Int {
        path.reduce(16) { $0 + size(ofString: $1) } + size(ofMap: fields)
    }

    private static func size(ofString string: String) -> Int {
        string.utf8.count + 1
    }

    private static func size(ofMap map: [String: Any]) -> Int {
        map.reduce(32) { $0 + size(ofString: $1.key) + size(ofValue: $1.value) }
    }

    private static func size(ofValue value: Any) -> Int {
        switch value {
        case let string as String: size(ofString: string)
        case let map as [String: Any]: size(ofMap: map)
        case let array as [Any]: array.reduce(0) { $0 + size(ofValue: $1) }
        case is Bool: 1
        case is FirebaseFirestore.GeoPoint: 16
        // Numbers and timestamps, including the server timestamp.
        default: 8
        }
    }

    private static func fields(for route: TravelRoute, destination: GeoPoint, step: Int) -> [String: Any] {
        var fields: [String: Any] = [
            "schemaVersion": schemaVersion,
            // Server time, so that a wrong device clock cannot disturb the order.
            "savedAt": FieldValue.serverTimestamp(),
            "destination": FirebaseFirestore.GeoPoint(
                latitude: destination.latitude,
                longitude: destination.longitude
            ),
            "mode": storedValue(of: route.mode),
            "geometry": encoded(route.geometry, step: step),
            "duration": route.duration,
            "legs": route.legs.map { legFields($0, step: step) }
        ]
        fields["distance"] = route.distance
        fields["departure"] = route.departure.map(Timestamp.init(date:))
        fields["arrival"] = route.arrival.map(Timestamp.init(date:))
        return fields
    }

    private static func legFields(_ leg: TransitLeg, step: Int) -> [String: Any] {
        var fields: [String: Any] = [
            "kind": storedValue(of: leg.kind),
            "departure": Timestamp(date: leg.departure),
            "arrival": Timestamp(date: leg.arrival),
            "duration": leg.duration,
            "isRealTime": leg.isRealTime,
            "geometry": encoded(leg.geometry, step: step)
        ]
        fields["lineName"] = leg.lineName.map(shortened)
        fields["headsign"] = leg.headsign.map(shortened)
        fields["fromName"] = leg.fromName.map(shortened)
        fields["toName"] = leg.toName.map(shortened)
        fields["departureTimeZone"] = leg.departureTimeZone?.identifier
        fields["arrivalTimeZone"] = leg.arrivalTimeZone?.identifier
        return fields
    }

    private static func encoded(_ points: [GeoPoint], step: Int) -> String {
        let kept = step == 1 ? points : points.indices
            .filter { $0 % step == 0 || $0 == points.count - 1 }
            .map { points[$0] }
        return EncodedPolyline.encode(kept, precision: polylinePrecision)
    }

    private static func shortened(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.prefix(maximumTextLength)))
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

    // MARK: - Reading

    /// `documents` are the newest first, fetched with one more than `limit` so
    /// that `hasMore` is known. Unreadable ones are left out.
    static func page(of documents: [(id: String, fields: [String: Any])], limit: Int) -> RouteHistoryPage {
        RouteHistoryPage(
            entries: documents.prefix(limit).compactMap { entry(id: $0.id, fields: $0.fields) },
            hasMore: documents.count > limit
        )
    }

    /// `nil` for a document this version cannot read.
    static func entry(id: String, fields: [String: Any]) -> RouteHistoryEntry? {
        guard let id = UUID(uuidString: id),
              fields["schemaVersion"] as? Int == schemaVersion,
              let savedAt = fields["savedAt"] as? Timestamp,
              let destination = fields["destination"] as? FirebaseFirestore.GeoPoint,
              let mode = (fields["mode"] as? String).flatMap(mode(storedAs:)),
              let geometry = line(fields["geometry"]),
              let duration = fields["duration"] as? Double,
              let legFields = fields["legs"] as? [[String: Any]]
        else { return nil }
        let legs = legFields.compactMap(leg)
        // A route with a missing part would be wrong.
        guard legs.count == legFields.count else { return nil }

        return RouteHistoryEntry(
            id: id,
            savedAt: savedAt.dateValue(),
            destination: GeoPoint(latitude: destination.latitude, longitude: destination.longitude),
            route: TravelRoute(
                mode: mode,
                geometry: geometry,
                duration: duration,
                distance: fields["distance"] as? Double,
                legs: legs,
                departure: (fields["departure"] as? Timestamp)?.dateValue(),
                arrival: (fields["arrival"] as? Timestamp)?.dateValue()
            )
        )
    }

    private static func leg(_ fields: [String: Any]) -> TransitLeg? {
        guard let kind = fields["kind"] as? String,
              let departure = fields["departure"] as? Timestamp,
              let arrival = fields["arrival"] as? Timestamp,
              let duration = fields["duration"] as? Double,
              let isRealTime = fields["isRealTime"] as? Bool,
              let geometry = line(fields["geometry"])
        else { return nil }

        return TransitLeg(
            kind: self.kind(storedAs: kind),
            lineName: fields["lineName"] as? String,
            headsign: fields["headsign"] as? String,
            fromName: fields["fromName"] as? String,
            toName: fields["toName"] as? String,
            departure: departure.dateValue(),
            arrival: arrival.dateValue(),
            duration: duration,
            isRealTime: isRealTime,
            geometry: geometry,
            departureTimeZone: (fields["departureTimeZone"] as? String).flatMap(TimeZone.init(identifier:)),
            arrivalTimeZone: (fields["arrivalTimeZone"] as? String).flatMap(TimeZone.init(identifier:))
        )
    }

    private static func line(_ value: Any?) -> [GeoPoint]? {
        (value as? String).flatMap {
            EncodedPolyline.decode($0, precision: polylinePrecision, maximumPoints: maximumPoints)
        }
    }

    private static func mode(storedAs value: String) -> TravelMode? {
        TravelMode.allCases.first { storedValue(of: $0) == value }
    }

    private static func kind(storedAs value: String) -> TransitLeg.Kind {
        let kinds: [TransitLeg.Kind] = [.walk, .bus, .trolleybus, .tram, .subway, .rail, .ferry]
        return kinds.first { storedValue(of: $0) == value } ?? .other
    }
}
