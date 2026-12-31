import XCTest
@testable import Pathfinder

@MainActor
final class EncodedPolylineTests: XCTestCase {

    private func point(_ latitude: Double, _ longitude: Double) -> GeoPoint {
        GeoPoint(latitude: latitude, longitude: longitude)
    }

    private func decode(_ text: String, precision: Int) -> [GeoPoint]? {
        EncodedPolyline.decode(text, precision: precision, maximumPoints: 1_000)
    }

    /// The example from Google's description of the format.
    func testEncode_googleSample_atPrecision5() {
        let points = [point(38.5, -120.2), point(40.7, -120.95), point(43.252, -126.453)]

        XCTAssertEqual(EncodedPolyline.encode(points, precision: 5), "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    }

    func testRoundTrip_atPrecision6_withNegativesAndExtremes() {
        let points = [
            point(-33.868820, 151.209296), point(-33.868821, 151.209295), point(0, 0),
            point(-90, -180), point(90, 180), point(-0.000001, 0.000001)
        ]

        let encoded = EncodedPolyline.encode(points, precision: 6)

        XCTAssertEqual(decode(encoded, precision: 6), points)
    }

    func testEncode_roundsAndIsStableWhenEncodedAgain() throws {
        let encoded = EncodedPolyline.encode([point(1.0000004, -1.0000006)], precision: 6)

        let decoded = try XCTUnwrap(decode(encoded, precision: 6))

        XCTAssertEqual(decoded, [point(1, -1.000001)])
        XCTAssertEqual(EncodedPolyline.encode(decoded, precision: 6), encoded)
    }

    func testEncode_empty() {
        XCTAssertEqual(EncodedPolyline.encode([], precision: 6), "")
    }

    func testEncode_leavesOutInvalidPoints() {
        let valid = [point(1, 2), point(3, 4)]
        let mixed = [
            point(.nan, 0), valid[0], point(91, 0), point(0, -181), valid[1], point(0, .infinity)
        ]

        XCTAssertEqual(
            EncodedPolyline.encode(mixed, precision: 6),
            EncodedPolyline.encode(valid, precision: 6)
        )
        XCTAssertEqual(EncodedPolyline.encode([point(.nan, .nan)], precision: 6), "")
    }

    func testEncode_clampsPrecision() {
        let points = [point(12.34567891, -98.76543219)]

        XCTAssertEqual(
            EncodedPolyline.encode(points, precision: 0), EncodedPolyline.encode(points, precision: 1)
        )
        XCTAssertEqual(
            EncodedPolyline.encode(points, precision: 20), EncodedPolyline.encode(points, precision: 7)
        )
    }
}
