import CoreLocation
import XCTest
@testable import Pathfinder

@MainActor
final class FreeTransitCityTests: XCTestCase {

    private let lviv = GeoPoint(latitude: 49.8397, longitude: 24.0297)
    private let london = GeoPoint(latitude: 51.5074, longitude: -0.1278)
    private let tokyo = GeoPoint(latitude: 35.6762, longitude: 139.6503)
    private let boryspil = GeoPoint(latitude: 50.3450, longitude: 30.8947)
    private let zhuliany = GeoPoint(latitude: 50.4019, longitude: 30.4519)
    private let jfk = GeoPoint(latitude: 40.6413, longitude: -73.7781)

    private var newYorkPlaces: [GeoPoint] {
        [
            GeoPoint(latitude: 40.7580, longitude: -73.9855), // Manhattan
            GeoPoint(latitude: 40.6782, longitude: -73.9442), // Brooklyn
            GeoPoint(latitude: 40.7282, longitude: -73.7949), // Queens
            GeoPoint(latitude: 40.8448, longitude: -73.8648), // The Bronx
            GeoPoint(latitude: 40.5795, longitude: -74.1502), // Staten Island
            GeoPoint(latitude: 40.5123, longitude: -74.2512), // Tottenville
            jfk
        ]
    }

    func testCentres_areInsideTheirOwnCityOnly() {
        XCTAssertEqual(FreeTransitCity.allCases, [.kyiv, .newYork])
        XCTAssertTrue(FreeTransitCity.kyiv.contains(FreeTransitCity.kyiv.centre))
        XCTAssertTrue(FreeTransitCity.newYork.contains(FreeTransitCity.newYork.centre))
        XCTAssertFalse(FreeTransitCity.kyiv.contains(FreeTransitCity.newYork.centre))
        XCTAssertFalse(FreeTransitCity.newYork.contains(FreeTransitCity.kyiv.centre))
    }

    func testNewYork_containsTheFiveBoroughsAndJFK() {
        for point in newYorkPlaces {
            XCTAssertTrue(FreeTransitCity.newYork.contains(point), "\(point)")
        }
    }

    func testKyiv_containsItsAirports() {
        XCTAssertTrue(FreeTransitCity.kyiv.contains(boryspil))
        XCTAssertTrue(FreeTransitCity.kyiv.contains(zhuliany))
    }

    func testOtherCities_areInNeither() {
        for point in [lviv, london, tokyo] {
            for city in FreeTransitCity.allCases {
                XCTAssertFalse(city.contains(point), "\(city): \(point)")
            }
        }
    }

    /// North of each centre, 200 m to either side of the edge.
    func testEdge_isThirtyFiveKilometresFromTheCentre() {
        XCTAssertEqual(FreeTransitCity.radius, 35_000)
        for city in FreeTransitCity.allCases {
            for (metres, isInside) in [(34_800.0, true), (35_200.0, false)] {
                // A degree of latitude is about 111.1 km at these latitudes.
                let point = GeoPoint(
                    latitude: city.centre.latitude + metres / 111_130,
                    longitude: city.centre.longitude
                )

                XCTAssertEqual(city.contains(point), isInside, "\(city): \(metres)")
            }
        }
    }

    func testFreeTrip_needsBothEndsInTheSameCity() {
        XCTAssertTrue(FreeTransitCity.isFreeTrip(from: boryspil, to: zhuliany))
        XCTAssertTrue(FreeTransitCity.isFreeTrip(from: jfk, to: FreeTransitCity.newYork.centre))

        let kyiv = FreeTransitCity.kyiv.centre
        let others = [FreeTransitCity.newYork.centre, lviv]
        for other in others {
            XCTAssertFalse(FreeTransitCity.isFreeTrip(from: kyiv, to: other), "\(other)")
            XCTAssertFalse(FreeTransitCity.isFreeTrip(from: other, to: kyiv), "\(other)")
        }
        XCTAssertFalse(FreeTransitCity.isFreeTrip(from: london, to: london))
    }

    func testInvalidPoints_areOutside() {
        let points = [
            GeoPoint(latitude: .nan, longitude: 30.5234),
            GeoPoint(latitude: 50.4501, longitude: .infinity),
            GeoPoint(latitude: 91, longitude: 30.5234),
            GeoPoint(latitude: 50.4501, longitude: 181)
        ]
        for point in points {
            XCTAssertFalse(FreeTransitCity.kyiv.contains(point), "\(point)")
            XCTAssertFalse(FreeTransitCity.isFreeTrip(from: FreeTransitCity.kyiv.centre, to: point), "\(point)")
        }
    }
}
