import XCTest
@testable import Pathfinder

@MainActor
final class TransitousRouteParserTests: XCTestCase {

    private typealias Fixtures = TransitousFixtures

    private let a = GeoPoint(latitude: 50.1, longitude: 30.1)
    private let b = GeoPoint(latitude: 50.2, longitude: 30.2)
    private let c = GeoPoint(latitude: 50.3, longitude: 30.3)
    private let d = GeoPoint(latitude: 50.4, longitude: 30.4)

    private func parse(_ itineraries: [Any]) throws -> TravelRoute {
        try TransitousRouteParser.route(from: Fixtures.body(itineraries))
    }

    private func singleLeg(_ leg: [String: Any]) throws -> TransitLeg {
        // A ride beside it keeps a walking leg usable.
        let ride = Fixtures.leg("TRAM", from: 10, to: 20)
        return try XCTUnwrap(parse([Fixtures.itinerary(to: 20, legs: [leg, ride])]).legs.first)
    }

    private func assertNoJourney(_ itineraries: [Any], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try parse(itineraries), file: file, line: line) {
            XCTAssertEqual($0 as? RouteError, .transitUnavailable, file: file, line: line)
        }
    }

    // MARK: Selection

    func testRoute_mapsTimesAndLegs() throws {
        let walk = Fixtures.leg("WALK", from: 2, to: 7, points: [a, b], extra: [
            "from": ["name": "START"], "duration": 240, "routeShortName": "x", "headsign": "x"
        ])
        let bus = Fixtures.leg("BUS", from: 9, to: 20, points: [b, c], extra: [
            "to": ["name": "END"], "routeShortName": "24", "headsign": " Centre ", "realTime": true
        ])

        let route = try parse([Fixtures.itinerary(from: 2, to: 20, legs: [walk, bus])])

        XCTAssertEqual(route.mode, .transit)
        XCTAssertEqual(route.duration, 18 * 60)
        XCTAssertEqual(route.departure, Fixtures.date(2))
        XCTAssertEqual(route.arrival, Fixtures.date(20))
        XCTAssertNil(route.distance)
        XCTAssertEqual(route.legs, [
            TransitLeg(
                kind: .walk, lineName: nil, headsign: nil, fromName: nil, toName: "B",
                departure: Fixtures.date(2), arrival: Fixtures.date(7), duration: 240,
                isRealTime: false, geometry: [a, b]
            ),
            TransitLeg(
                kind: .bus, lineName: "24", headsign: "Centre", fromName: "A", toName: nil,
                departure: Fixtures.date(9), arrival: Fixtures.date(20), duration: 11 * 60,
                isRealTime: true, geometry: [b, c]
            )
        ])
    }

    func testSelection_earliestArrivalWins() throws {
        let route = try parse([
            Fixtures.itinerary(to: 30, transfers: 0),
            Fixtures.itinerary(to: 20, transfers: 3),
            Fixtures.itinerary(to: 25, transfers: 0)
        ])

        XCTAssertEqual(route.arrival, Fixtures.date(20))
    }

    func testSelection_sameArrival_fewerTransfersWins() throws {
        let route = try parse([
            Fixtures.itinerary(from: 1, to: 20, transfers: nil),
            Fixtures.itinerary(from: 2, to: 20, transfers: 2),
            Fixtures.itinerary(from: 3, to: 20, transfers: 1)
        ])

        XCTAssertEqual(route.departure, Fixtures.date(3))
    }

    func testSelection_skipsCancelledAndWalkOnly() throws {
        let cancelled: [[String: Any]] = [
            ["cancelled": true],
            ["from": ["name": "A", "cancelled": true]],
            ["to": ["name": "B", "cancelled": true]]
        ]
        var itineraries: [Any] = cancelled.map {
            Fixtures.itinerary(to: 5, legs: [Fixtures.leg(to: 5, extra: $0)])
        }
        itineraries.append(Fixtures.itinerary(to: 6, legs: [Fixtures.leg("WALK", to: 6)]))
        assertNoJourney(itineraries)

        itineraries.append(Fixtures.itinerary(to: 40))

        XCTAssertEqual(try parse(itineraries).arrival, Fixtures.date(40))
    }

    func testSelection_skipsImpossibleTimes() {
        assertNoJourney([
            Fixtures.itinerary(from: 10, to: 10),
            Fixtures.itinerary(from: 10, to: 5),
            Fixtures.itinerary(to: 8 * 24 * 60),
            Fixtures.itinerary(legs: [Fixtures.leg(from: 8, to: 2)])
        ])
    }

    func testSelection_brokenItineraryBesideGoodOne() throws {
        var noMode = Fixtures.leg()
        noMode["mode"] = nil
        let route = try parse([
            Fixtures.itinerary(to: 5, legs: [noMode]),
            ["startTime": "soon", "endTime": "later", "legs": []],
            "text",
            NSNull(),
            Fixtures.itinerary(to: 30)
        ])

        XCTAssertEqual(route.arrival, Fixtures.date(30))
    }

    // MARK: Legs

    func testModes_mapToKinds() throws {
        let cases: [(String, TransitLeg.Kind)] = [
            ("WALK", .walk), ("BUS", .bus), ("COACH", .bus), ("TRAM", .tram), ("SUBWAY", .subway),
            ("FERRY", .ferry), ("RAIL", .rail), ("METRO", .rail), ("SUBURBAN", .rail),
            ("HOVERCRAFT", .other)
        ]
        for (mode, kind) in cases {
            XCTAssertEqual(try singleLeg(Fixtures.leg(mode)).kind, kind, mode)
        }
    }

    func testRouteType_marksTrolleybus() throws {
        for type in [11, 800] {
            XCTAssertEqual(try singleLeg(Fixtures.leg("BUS", extra: ["routeType": type])).kind, .trolleybus)
            XCTAssertEqual(try singleLeg(Fixtures.leg("WALK", extra: ["routeType": type])).kind, .walk)
        }
        XCTAssertEqual(try singleLeg(Fixtures.leg("BUS", extra: ["routeType": 3])).kind, .bus)
    }

    func testTexts_preferDisplayNameAndAreTrimmedAndLimited() throws {
        let leg = try singleLeg(Fixtures.leg(extra: [
            "displayName": "T5", "routeShortName": "5",
            "headsign": String(repeating: "h", count: 500),
            "from": ["name": "   "], "to": [:] as [String: Any]
        ]))

        XCTAssertEqual(leg.lineName, "T5")
        XCTAssertEqual(leg.headsign?.count, 100)
        XCTAssertNil(leg.fromName)
        XCTAssertNil(leg.toName)
    }

    // MARK: Geometry

    func testGeometry_dropsOnlyTheSharedPoint() throws {
        let legs = [
            Fixtures.leg("WALK", from: 0, to: 2, points: [a, b]),
            Fixtures.leg("BUS", from: 2, to: 4, points: [b, c], precision: 7),
            Fixtures.leg("BUS", from: 4, to: 6),
            Fixtures.leg("WALK", from: 6, to: 10, points: [d, a], precision: 5)
        ]

        let route = try parse([Fixtures.itinerary(legs: legs)])

        XCTAssertEqual(route.geometry, [a, b, c, d, a])
        XCTAssertEqual(route.legs.map(\.geometry), [[a, b], [b, c], [], [d, a]])
    }

    func testGeometry_unreadableLine_keepsTheLegWithoutPoints() throws {
        let leg = try singleLeg(Fixtures.leg(extra: ["legGeometry": ["points": "~~~", "precision": 6]]))

        XCTAssertEqual(leg.geometry, [])
    }

    // MARK: Polyline

    private func decode(_ text: String, precision: Int = 5, limit: Int = 100) -> [GeoPoint]? {
        EncodedPolyline.decode(text, precision: precision, maximumPoints: limit)
    }

    private let sample = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"

    func testPolyline_publishedSample() {
        XCTAssertEqual(decode(sample), [
            GeoPoint(latitude: 38.5, longitude: -120.2),
            GeoPoint(latitude: 40.7, longitude: -120.95),
            GeoPoint(latitude: 43.252, longitude: -126.453)
        ])
        XCTAssertEqual(decode(""), [])
    }

    func testPolyline_precisionsIncludingExtremes() {
        let points = [
            GeoPoint(latitude: -90, longitude: -180),
            GeoPoint(latitude: 90, longitude: 180),
            GeoPoint(latitude: 50.12345, longitude: -30.54321)
        ]
        for precision in [5, 6, 7] {
            let encoded = Fixtures.encode(points, precision: precision)

            XCTAssertEqual(decode(encoded, precision: precision), points, "precision \(precision)")
        }
    }

    func testPolyline_malformedInput_isNil() {
        for precision in [-1, 0, 8] {
            XCTAssertNil(decode(sample, precision: precision), "precision \(precision)")
        }
        XCTAssertNil(decode(String(sample.dropLast())), "Cut inside a number")
        XCTAssertNil(decode("_p~iF"), "Latitude without longitude")
        XCTAssertNil(decode(String(repeating: "~", count: 1_000)), "Endless continuation")
        for bad in [" ", "_p~iF ps|U", "é", "\u{7F}\u{7F}", "??\n"] {
            XCTAssertNil(decode(bad), bad.debugDescription)
        }
    }

    func testPolyline_outOfRange_isNil() {
        for point in [GeoPoint(latitude: 91, longitude: 0), GeoPoint(latitude: 0, longitude: -181)] {
            XCTAssertNil(decode(Fixtures.encode([point], precision: 5)))
        }
        // A precision 6 line read as precision 5 leaves the globe.
        XCTAssertNil(decode(Fixtures.encode([a], precision: 6)))
    }

    func testPolyline_pointLimit() {
        XCTAssertEqual(decode(sample, limit: 3)?.count, 3)
        XCTAssertNil(decode(sample, limit: 2))
    }

    // MARK: Time zones

    private func leg(from: Any?, to: Any?) throws -> TransitLeg {
        var start: [String: Any] = ["name": "A"]
        var end: [String: Any] = ["name": "B"]
        start["tz"] = from
        end["tz"] = to
        return try singleLeg(Fixtures.leg(extra: ["from": start, "to": end]))
    }

    func testTimeZone_isReadSeparatelyForEachEnd() throws {
        let leg = try leg(from: "Europe/Kyiv", to: "Europe/Warsaw")

        XCTAssertEqual(leg.departureTimeZone?.identifier, "Europe/Kyiv")
        XCTAssertEqual(leg.arrivalTimeZone?.identifier, "Europe/Warsaw")
    }

    func testTimeZone_unusableValueIsNilAndKeepsTheItinerary() throws {
        let values: [Any?] = [nil, NSNull(), "Mars/Olympus", "", 7, true, ["a"], ["id": "Europe/Kyiv"]]
        for value in values {
            let leg = try leg(from: value, to: "Europe/Kyiv")

            XCTAssertNil(leg.departureTimeZone, "\(String(describing: value))")
            XCTAssertEqual(leg.arrivalTimeZone?.identifier, "Europe/Kyiv")
            XCTAssertNil(try self.leg(from: "Europe/Kyiv", to: value).arrivalTimeZone)
        }
    }

    // MARK: Ties

    func testSelection_sameArrivalAndTransfers_laterStartWinsInEitherOrder() throws {
        let early = Fixtures.itinerary(from: 1, to: 20, transfers: 1)
        let late = Fixtures.itinerary(from: 5, to: 20, transfers: 1)
        for itineraries in [[early, late], [late, early]] {
            XCTAssertEqual(try parse(itineraries).departure, Fixtures.date(5))
        }
    }

    func testSelection_arrivalAndTransfersRankBeforeLaterStart() throws {
        let earlierArrival = [
            Fixtures.itinerary(from: 1, to: 19, transfers: 3),
            Fixtures.itinerary(from: 10, to: 20, transfers: 0)
        ]
        let fewerTransfers = [
            Fixtures.itinerary(from: 1, to: 20, transfers: 0),
            Fixtures.itinerary(from: 10, to: 20, transfers: 1)
        ]
        for itineraries in [earlierArrival, Array(earlierArrival.reversed())] {
            XCTAssertEqual(try parse(itineraries).arrival, Fixtures.date(19))
        }
        for itineraries in [fewerTransfers, Array(fewerTransfers.reversed())] {
            XCTAssertEqual(try parse(itineraries).departure, Fixtures.date(1))
        }
    }

    // MARK: Dates

    /// An itinerary written with the given date texts for its single leg.
    private func dated(_ start: String, _ end: String) -> [String: Any] {
        let times: [String: Any] = ["startTime": start, "endTime": end]
        var itinerary = Fixtures.itinerary(legs: [Fixtures.leg(extra: times)])
        itinerary.merge(times) { _, new in new }
        return itinerary
    }

    func testDates_everyAcceptedForm() throws {
        let cases: [(String, Double)] = [
            ("2026-12-29T12:10:00Z", 600),
            ("2026-12-29T12:10:00.250Z", 600.25),
            ("2026-12-29T14:10:00+02:00", 600),
            ("2026-12-29T14:10:00.250+02:00", 600.25),
            ("2026-12-29T07:10:00-05:00", 600)
        ]
        for (text, seconds) in cases {
            let route = try parse([dated("2026-12-29T12:00:00Z", text)])

            let arrival = try XCTUnwrap(route.arrival, text)
            XCTAssertEqual(arrival.timeIntervalSince(Fixtures.base), seconds, accuracy: 0.001, text)
            XCTAssertEqual(route.legs.first?.arrival, arrival, text)
        }
    }

    func testDates_mixedFormsInOneBody_invalidDropsOnlyThatItinerary() throws {
        let invalid = dated("2026-12-29T12:00:00Z", "2026-12-29 noon")
        let zulu = dated("2026-12-29T12:00:00Z", "2026-12-29T12:40:00Z")
        let fraction = dated("2026-12-29T12:00:00.250Z", "2026-12-29T12:30:00.250Z")
        let offset = dated("2026-12-29T14:00:00+02:00", "2026-12-29T14:20:00+02:00")

        XCTAssertEqual(try parse([invalid, zulu, fraction, offset]).arrival, Fixtures.date(20))
        XCTAssertEqual(try parse([invalid, zulu, fraction]).arrival, Fixtures.date(30).addingTimeInterval(0.25))
        XCTAssertEqual(try parse([invalid, zulu]).arrival, Fixtures.date(40))
        assertNoJourney([invalid])
    }
}
