//
//  EncodedPolyline.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Google's encoded polyline format with a variable precision.
nonisolated enum EncodedPolyline {
    /// Enough for any coordinate at precision 7, and far from overflowing.
    private static let maximumShift = 35

    /// Coordinates are rounded to `precision` decimal places, so decoding gives
    /// the rounded points and encoding those again gives the same text.
    /// Invalid points are left out. `precision` is 1 to 7, as for `decode`.
    static func encode(_ points: [GeoPoint], precision: Int) -> String {
        let factor = (0..<min(max(precision, 1), 7)).reduce(1.0) { value, _ in value * 10 }
        var bytes: [UInt8] = []
        var latitude: Int64 = 0
        var longitude: Int64 = 0

        func append(_ delta: Int64) {
            var value = delta < 0 ? ~(delta << 1) : delta << 1
            while value >= 0x20 {
                bytes.append(UInt8((value & 0x1F) | 0x20) + 63)
                value >>= 5
            }
            bytes.append(UInt8(value) + 63)
        }

        for point in points where point.isValid {
            let nextLatitude = Int64((point.latitude * factor).rounded())
            let nextLongitude = Int64((point.longitude * factor).rounded())
            append(nextLatitude - latitude)
            append(nextLongitude - longitude)
            latitude = nextLatitude
            longitude = nextLongitude
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// `nil` for malformed input, coordinates out of range or too many points.
    static func decode(_ encoded: String, precision: Int, maximumPoints: Int) -> [GeoPoint]? {
        guard (1...7).contains(precision) else { return nil }
        let factor = (0..<precision).reduce(1.0) { value, _ in value * 10 }

        var bytes = encoded.utf8.makeIterator()
        var next = bytes.next()
        var latitude: Int64 = 0
        var longitude: Int64 = 0
        var points: [GeoPoint] = []

        func delta() -> Int64? {
            var result: Int64 = 0
            var shift = 0
            while let byte = next, shift <= maximumShift {
                next = bytes.next()
                let chunk = Int64(byte) - 63
                guard (0...63).contains(chunk) else { return nil }
                result |= (chunk & 0x1F) << shift
                shift += 5
                if chunk < 0x20 {
                    return result & 1 == 0 ? result >> 1 : ~(result >> 1)
                }
            }
            return nil
        }

        while next != nil {
            guard points.count < maximumPoints,
                  let latitudeDelta = delta(),
                  let longitudeDelta = delta()
            else { return nil }
            latitude += latitudeDelta
            longitude += longitudeDelta

            let point = GeoPoint(latitude: Double(latitude) / factor, longitude: Double(longitude) / factor)
            guard point.isValid else { return nil }
            points.append(point)
        }
        return points
    }
}
