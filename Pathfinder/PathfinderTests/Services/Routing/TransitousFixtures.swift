import Foundation
@testable import Pathfinder

/// Small hand-made `plan` bodies.
enum TransitousFixtures {
    /// Minutes are counted from 2026-12-29 12:00:00 UTC.
    static let base = Date(timeIntervalSince1970: 1_798_545_600)

    static func date(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }

    private static func stamp(_ minutes: Double) -> String {
        ISO8601DateFormatter().string(from: date(minutes))
    }

    static func leg(
        _ mode: String = "BUS",
        from: Double = 0,
        to: Double = 10,
        points: [GeoPoint]? = nil,
        precision: Int = 6,
        extra: [String: Any] = [:]
    ) -> [String: Any] {
        var leg: [String: Any] = [
            "mode": mode, "startTime": stamp(from), "endTime": stamp(to),
            "from": ["name": "A"], "to": ["name": "B"]
        ]
        if let points {
            leg["legGeometry"] = ["points": encode(points, precision: precision), "precision": precision]
        }
        return leg.merging(extra) { _, new in new }
    }

    static func itinerary(
        from: Double = 0,
        to: Double = 10,
        transfers: Int? = 0,
        legs: [[String: Any]]? = nil
    ) -> [String: Any] {
        var itinerary: [String: Any] = [
            "startTime": stamp(from), "endTime": stamp(to),
            "legs": legs ?? [leg(from: from, to: to)]
        ]
        itinerary["transfers"] = transfers
        return itinerary
    }

    static func body(_ itineraries: [Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["itineraries": itineraries])
    }

    /// Google's polyline algorithm, written apart from the decoder under test.
    static func encode(_ points: [GeoPoint], precision: Int) -> String {
        let factor = pow(10, Double(precision))
        var previous: (Int64, Int64) = (0, 0)
        var result = ""
        func append(_ delta: Int64) {
            var value = delta < 0 ? ~(delta << 1) : delta << 1
            while value >= 0x20 {
                result.append(Character(UnicodeScalar(UInt8((0x20 | (value & 0x1F)) + 63))))
                value >>= 5
            }
            result.append(Character(UnicodeScalar(UInt8(value + 63))))
        }
        for point in points {
            let current = (
                Int64((point.latitude * factor).rounded()),
                Int64((point.longitude * factor).rounded())
            )
            append(current.0 - previous.0)
            append(current.1 - previous.1)
            previous = current
        }
        return result
    }
}
