import MapboxMaps
import XCTest
@testable import Pathfinder

/// Bounds, stored metadata and error mapping.
@MainActor
final class OfflineMapModelTests: XCTestCase {

    // MARK: Bounds

    func testBounds_ordinaryRectangle_isValid() {
        XCTAssertTrue(OfflineMapBounds.box().isValid)
        XCTAssertFalse(OfflineMapBounds.box().isTooLarge)
    }

    func testBounds_invertedEmptyAntimeridianAndNonFinite_areInvalid() {
        let invalid: [OfflineMapBounds] = [
            .box(south: 51, north: 50),
            .box(west: 31, east: 30),
            .box(south: 50, north: 50),
            .box(west: 30, east: 30),
            .box(west: 179.9, east: -179.9),
            .box(south: .nan),
            .box(west: .nan),
            .box(north: .nan),
            .box(east: .nan),
            .box(north: .infinity),
            .box(north: 90.001),
            .box(east: 180.001)
        ]
        for bounds in invalid {
            XCTAssertFalse(bounds.isValid, "\(bounds)")
        }
    }

    func testBounds_oneDegreeAtEquator_hasKnownArea() {
        let bounds = OfflineMapBounds.box(south: 0, west: 0, north: 1, east: 1)

        XCTAssertEqual(bounds.areaSquareKilometres, 12_363.7, accuracy: 1)
        XCTAssertTrue(bounds.isTooLarge)
    }

    func testBounds_justBelowAndAboveLimit() {
        func bounds(area: Double) -> OfflineMapBounds {
            let width = 0.3
            let north = asin(area / (6_371.0 * 6_371.0 * width * .pi / 180)) * 180 / .pi
            return .box(south: 0, west: 0, north: north, east: width)
        }

        XCTAssertEqual(bounds(area: 999.99).areaSquareKilometres, 999.99, accuracy: 0.001)
        XCTAssertFalse(bounds(area: 999.99).isTooLarge)
        XCTAssertTrue(bounds(area: 1_000.01).isTooLarge)
    }

    // MARK: Metadata

    func testMetadata_roundTripsThroughJSON() throws {
        let metadata = OfflineRegionMetadata(name: "Київ", bounds: .box())
        let data = try JSONSerialization.data(withJSONObject: metadata.jsonObject)

        let restored = OfflineRegionMetadata(jsonObject: try JSONSerialization.jsonObject(with: data))

        XCTAssertEqual(restored, metadata)
    }

    func testMetadata_integerCoordinates_areRead() throws {
        // Stored JSON reaches the app as Foundation numbers, not as Swift `Int`.
        let json = Data(#"{"south":1,"west":2,"north":3,"east":4}"#.utf8)

        let restored = OfflineRegionMetadata(jsonObject: try JSONSerialization.jsonObject(with: json))

        XCTAssertEqual(restored.bounds, .box(south: 1, west: 2, north: 3, east: 4))
        XCTAssertNil(restored.name)
    }

    func testMetadata_malformed_dropsOnlyWhatIsUnreadable() {
        for object in [nil, "text", 7, [1, 2]] as [Any?] {
            XCTAssertEqual(OfflineRegionMetadata(jsonObject: object), OfflineRegionMetadata(name: nil, bounds: nil))
        }
        let cases: [[String: Any]] = [
            ["name": "a", "south": 1.0, "west": 2.0, "north": 3.0],
            ["name": "a", "south": "1", "west": 2.0, "north": 3.0, "east": 4.0],
            ["name": "a", "south": 3.0, "west": 2.0, "north": 1.0, "east": 4.0]
        ]
        for object in cases {
            XCTAssertEqual(OfflineRegionMetadata(jsonObject: object), OfflineRegionMetadata(name: "a", bounds: nil))
        }
        XCTAssertNil(OfflineRegionMetadata(jsonObject: ["name": 5]).name)
    }

    // MARK: Errors

    func testError_mapping() {
        let cases: [(any Error, OfflineMapError)] = [
            (OfflineMapError.regionTooLarge, .regionTooLarge),
            (CancellationError(), .cancelled),
            (TileRegionError.canceled(""), .cancelled),
            (TileRegionError.diskFull(""), .storage),
            (TileRegionError.tileCountExceeded(""), .tileLimitExceeded),
            (TileRegionError.tilesetDescriptor(""), .network),
            (TileRegionError.partialLoad(""), .network),
            (TileRegionError.doesNotExist(""), .unknown),
            (TileRegionError.other(""), .unknown),
            (StylePackError.canceled(""), .cancelled),
            (StylePackError.diskFull(""), .storage),
            (StylePackError.doesNotExist(""), .unknown),
            (StylePackError.other(""), .unknown),
            (URLError(.notConnectedToInternet), .network),
            (URLError(.cancelled), .cancelled),
            (NSError(domain: "x", code: 1), .unknown)
        ]
        for (error, expected) in cases {
            XCTAssertEqual(OfflineMapError(error), expected, "\(error)")
        }
    }
}
