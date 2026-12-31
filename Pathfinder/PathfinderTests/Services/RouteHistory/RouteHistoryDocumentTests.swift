import FirebaseFirestore
import XCTest
@testable import Pathfinder

@MainActor
final class RouteHistoryDocumentTests: XCTestCase {

    private typealias Point = Pathfinder.GeoPoint

    private let id = UUID(uuidString: "A1B2C3D4-0000-4000-8000-ABCDEF012345")!
    private let destination = Pathfinder.GeoPoint(latitude: 49.842957, longitude: 24.031111)
    private let line = [
        Pathfinder.GeoPoint(latitude: 50.450001, longitude: 30.523333),
        Pathfinder.GeoPoint(latitude: -0.000001, longitude: -30.5),
        Pathfinder.GeoPoint(latitude: 49.842957, longitude: 24.031111)
    ]
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let savedAt = Date(timeIntervalSince1970: 1_800_000_500)

    private func fields(_ route: TravelRoute) throws -> [String: Any] {
        try RouteHistoryDocument.fields(for: route, id: id, destination: destination, userID: "user-1")
    }

    /// What a read returns: the server has replaced the timestamp placeholder.
    private func stored(_ route: TravelRoute) throws -> [String: Any] {
        var fields = try fields(route)
        fields["savedAt"] = Timestamp(date: savedAt)
        return fields
    }

    private func entry(_ fields: [String: Any]) -> RouteHistoryEntry? {
        RouteHistoryDocument.entry(id: id.uuidString, fields: fields)
    }

    private func walking(_ geometry: [Pathfinder.GeoPoint]? = nil, distance: Double? = 1_200) -> TravelRoute {
        TravelRoute(mode: .walking, geometry: geometry ?? line, duration: 900, distance: distance)
    }

    private func leg(
        _ kind: TransitLeg.Kind = .bus,
        name: String? = "24",
        zone: TimeZone? = nil,
        geometry: [Pathfinder.GeoPoint]? = nil
    ) -> TransitLeg {
        TransitLeg(
            kind: kind, lineName: name, headsign: name, fromName: name, toName: name,
            departure: start, arrival: start.addingTimeInterval(300), duration: 300,
            isRealTime: true, geometry: geometry ?? line,
            departureTimeZone: zone, arrivalTimeZone: zone
        )
    }

    private func transit(_ legs: [TransitLeg]) -> TravelRoute {
        TravelRoute(
            mode: .transit, geometry: line, duration: 1_500, distance: 5_000, legs: legs,
            departure: start, arrival: start.addingTimeInterval(1_500)
        )
    }

    // MARK: - Round trip

    func testRoundTrip_walkingAndDriving() throws {
        let driving = TravelRoute(mode: .driving, geometry: line, duration: 123.5, distance: nil)
        for route in [walking(), driving] {
            let entry = try XCTUnwrap(entry(stored(route)))

            XCTAssertEqual(entry.route, route)
            XCTAssertEqual(entry.id, id)
            XCTAssertEqual(entry.destination, destination)
            XCTAssertEqual(entry.savedAt, savedAt)
        }
    }

    func testRoundTrip_transitWithEveryLegKindAndTimeZones() throws {
        let kyiv = TimeZone(identifier: "Europe/Kyiv")
        let warsaw = TimeZone(identifier: "Europe/Warsaw")
        let kinds: [TransitLeg.Kind] = [.walk, .bus, .trolleybus, .tram, .subway, .rail, .ferry, .other]
        var legs = kinds.map { leg($0, zone: kyiv) }
        // Nothing optional at all, and no line.
        legs.append(TransitLeg(
            kind: .walk, lineName: nil, headsign: nil, fromName: nil, toName: nil,
            departure: start, arrival: start, duration: 0, isRealTime: false, geometry: []
        ))
        var crossing = leg(.rail)
        crossing.departureTimeZone = kyiv
        crossing.arrivalTimeZone = warsaw
        legs.append(crossing)
        let route = transit(legs)

        let entry = try XCTUnwrap(entry(stored(route)))

        XCTAssertEqual(entry.route, route)
    }

    func testWriting_usesServerTimestampAndLeavesOutMissingValues() throws {
        let fields = try fields(walking(distance: nil))

        XCTAssertTrue(fields["savedAt"] is FieldValue)
        XCTAssertEqual(fields["mode"] as? String, "walking")
        XCTAssertNil(fields["distance"])
        XCTAssertNil(fields["departure"])
        XCTAssertNil(fields["arrival"])
    }

    func testWriting_shortensLongTexts() throws {
        let long = String(repeating: "є", count: 500)

        let entry = try XCTUnwrap(entry(stored(transit([leg(name: long)]))))

        let leg = try XCTUnwrap(entry.route.legs.first)
        for text in [leg.lineName, leg.headsign, leg.fromName, leg.toName] {
            XCTAssertEqual(text?.unicodeScalars.count, RouteHistoryDocument.maximumTextLength)
        }
    }

    // MARK: - Size

    /// Name: 16 + "users" 6 + "u" 2 + "paths" 6 + "doc" 4 = 34.
    /// Fields: a/"xy" 2+3, flag 5+1, n 2+8, p 2+16, list 5+(3+8), m 2+(32+2+1) = 92.
    /// Plus 32 for the document.
    func testEstimatedSize_matchesAHandCalculation() {
        let fields: [String: Any] = [
            "a": "xy",
            "flag": true,
            "n": 1.5,
            "p": FirebaseFirestore.GeoPoint(latitude: 1, longitude: 2),
            "list": ["ab", 7] as [Any],
            "m": ["k": ""] as [String: Any]
        ]

        XCTAssertEqual(
            RouteHistoryDocument.estimatedSize(of: fields, path: ["users", "u", "paths", "doc"]),
            34 + 92 + 32
        )
    }

    func testEstimatedSize_countsUTF8BytesAndTimestamps() {
        let fields: [String: Any] = ["є": "є", "t": Timestamp(date: start), "s": FieldValue.serverTimestamp()]

        // Name 16; є/є 3+3, t 2+8, s 2+8; document 32.
        XCTAssertEqual(RouteHistoryDocument.estimatedSize(of: fields, path: []), 16 + 26 + 32)
    }

    func testSizeInBytes_isTheEstimateOfTheWrittenDocument() throws {
        let fields = try fields(transit([leg()]))

        let path = ["users", "user-1", "paths", id.uuidString]
        XCTAssertEqual(
            fields["sizeInBytes"] as? Int,
            RouteHistoryDocument.estimatedSize(of: fields, path: path)
        )
    }

    /// Jumps far between neighbours, so that every point takes many bytes.
    private func huge(_ count: Int) -> [Pathfinder.GeoPoint] {
        (0..<count).map {
            let side = $0 % 2 == 0 ? 1.0 : -1.0
            return Point(latitude: side * 40 + Double($0 % 7) / 10, longitude: side * 100)
        }
    }

    func testHugeRoute_isThinnedKeepsBothEndsAndStaysUnderTheLimit() throws {
        // An even count, so the last point falls outside every stride.
        let points = huge(150_000)
        let route = transit([leg(geometry: points)])
        let whole = TravelRoute(
            mode: route.mode, geometry: points, duration: route.duration, distance: nil, legs: route.legs
        )

        let fields = try stored(whole)
        let result = try XCTUnwrap(entry(fields))

        let size = try XCTUnwrap(fields["sizeInBytes"] as? Int)
        XCTAssertLessThanOrEqual(size, RouteHistoryDocument.maximumSize)
        for kept in [result.route.geometry, result.route.legs[0].geometry] {
            XCTAssertLessThan(kept.count, points.count)
            XCTAssertGreaterThan(kept.count, 1_000)
            XCTAssertEqual(kept.first, points.first)
            XCTAssertEqual(kept.last, points.last)
        }
    }

    // MARK: - Refused

    func testFortyLegsAreKept_fortyOneAreRefused() throws {
        let most = transit(Array(repeating: leg(geometry: []), count: 40))
        XCTAssertEqual(try XCTUnwrap(entry(stored(most))).route.legs.count, 40)

        assertRefused(transit(Array(repeating: leg(geometry: []), count: 41)))
    }

    func testInvalidDestinationOrDuration_isRefused() {
        for duration in [Double.nan, .infinity] {
            assertRefused(TravelRoute(mode: .walking, geometry: line, duration: duration, distance: nil))
        }
        XCTAssertThrowsError(try RouteHistoryDocument.fields(
            for: walking(), id: id, destination: Point(latitude: 91, longitude: 0), userID: "u"
        ))
    }

    private func assertRefused(_ route: TravelRoute, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try fields(route), file: file, line: line) {
            XCTAssertEqual($0 as? RouteHistoryError, .failed, file: file, line: line)
        }
    }

    // MARK: - Reading

    func testUnreadableUnknownOrFutureDocuments_areSkipped() throws {
        let good = try stored(transit([leg()]))
        XCTAssertNotNil(entry(good))
        XCTAssertNil(RouteHistoryDocument.entry(id: "not-a-uuid", fields: good))

        for key in ["schemaVersion", "savedAt", "destination", "mode", "geometry", "duration", "legs"] {
            var broken = good
            broken[key] = nil
            XCTAssertNil(entry(broken), "without \(key)")
        }
        let changes: [(String, Any)] = [
            ("schemaVersion", 2), ("schemaVersion", "1"), ("mode", "flying"), ("geometry", "_p~iF"),
            ("savedAt", 5.0), ("legs", [["kind": "bus"]])
        ]
        for (key, value) in changes {
            var broken = good
            broken[key] = value
            XCTAssertNil(entry(broken), "\(key) = \(value)")
        }
    }

    func testOneBrokenLeg_dropsTheWholeEntry() throws {
        var fields = try stored(transit([leg(), leg()]))
        var legs = try XCTUnwrap(fields["legs"] as? [[String: Any]])
        legs[1]["departure"] = nil
        fields["legs"] = legs

        XCTAssertNil(entry(fields))
    }

    func testUnknownLegKindAndExtraKeys_areStillRead() throws {
        var fields = try stored(transit([leg()]))
        var legs = try XCTUnwrap(fields["legs"] as? [[String: Any]])
        legs[0]["kind"] = "funicular"
        legs[0]["addedLater"] = true
        fields["legs"] = legs
        fields["addedLater"] = "x"

        XCTAssertEqual(entry(fields)?.route.legs.first?.kind, .other)
    }

    func testPage_hasMoreOnlyBeyondTheLimit_andSkipsUnreadableOnes() throws {
        let good = try stored(walking())
        let ids = (0..<4).map { _ in UUID().uuidString }
        var documents = ids.map { (id: $0, fields: good) }
        documents[1].fields = [:]

        let cut = RouteHistoryDocument.page(of: documents, limit: 3)
        let exact = RouteHistoryDocument.page(of: documents, limit: 4)

        XCTAssertEqual(cut.entries.map(\.id.uuidString), [ids[0], ids[2]])
        XCTAssertTrue(cut.hasMore)
        XCTAssertEqual(exact.entries.count, 3)
        XCTAssertFalse(exact.hasMore)
        XCTAssertEqual(RouteHistoryDocument.page(of: [], limit: 3), RouteHistoryPage())
    }

    // MARK: - firestore.rules

    func testFieldNames_matchTheRules() throws {
        let rules = try pathRules()
        let allowed = try rulesList(in: rules, after: #"hasOnly\(\s*\["#)
        let required = try rulesList(in: rules, after: #"hasAll\(\s*\["#)

        XCTAssertEqual(Set(try fields(transit([leg()])).keys), allowed)
        XCTAssertEqual(Set(try fields(walking(distance: nil)).keys), required)
    }

    func testValuesAndLimits_matchTheRules() throws {
        let rules = try pathRules()

        XCTAssertEqual(
            try rulesList(in: rules, after: #"data\.mode in \["#),
            Set(TravelMode.allCases.map { RouteHistoryDocument.storedValue(of: $0) })
        )
        XCTAssertTrue(rules.contains("data.schemaVersion == \(RouteHistoryDocument.schemaVersion)"))
        XCTAssertTrue(rules.contains("data.geometry.size() <= \(RouteHistoryDocument.maximumSize)"))
        XCTAssertTrue(rules.contains("data.legs.size() <= \(RouteHistoryDocument.maximumLegs)"))
        XCTAssertTrue(rules.contains("match /users/{userId}/\(RouteHistoryDocument.subcollection)/{pathId}"))
        XCTAssertTrue(rules.contains("allow get, list, delete: if isOwner(userId);"))

        let start = try XCTUnwrap(rules.range(of: "pathId.matches('"))
        let pattern = String(rules[start.upperBound...].prefix { $0 != "'" })
        let id = UUID().uuidString
        XCTAssertNotNil(id.range(of: "^\(pattern)$", options: .regularExpression), pattern)
    }

    /// firestore.rules from the path validation to the end.
    private func pathRules() throws -> String {
        var root = URL(filePath: #filePath)
        // RouteHistory, Services, PathfinderTests, Pathfinder, repository.
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let rules = try String(contentsOf: root.appending(path: "firestore.rules"), encoding: .utf8)
        let start = try XCTUnwrap(rules.range(of: "function isValidPath"))
        return String(rules[start.lowerBound...])
    }

    private func rulesList(in rules: String, after pattern: String) throws -> Set<String> {
        let start = try XCTUnwrap(rules.range(of: pattern, options: .regularExpression))
        let list = rules[start.upperBound...].prefix { $0 != "]" }
        let parts = list.split(separator: "'", omittingEmptySubsequences: false)
        return Set(parts.enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) })
    }
}
