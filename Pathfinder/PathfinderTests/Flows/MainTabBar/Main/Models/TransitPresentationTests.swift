import XCTest
@testable import Pathfinder

@MainActor
final class TransitPresentationTests: XCTestCase {

    /// 2026-12-29 12:00:00 UTC.
    private let now = TransitousFixtures.base
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ seconds: Double) -> Date { now.addingTimeInterval(seconds) }

    private func leg(
        _ kind: TransitLeg.Kind = .bus,
        line: String? = "24",
        headsign: String? = nil,
        from: String? = "A",
        to: String? = "B",
        duration: Double = 300,
        live: Bool = false
    ) -> TransitLeg {
        TransitLeg(
            kind: kind, lineName: line, headsign: headsign, fromName: from, toName: to,
            departure: date(600), arrival: date(900), duration: duration,
            isRealTime: live, geometry: []
        )
    }

    private func present(
        _ legs: [TransitLeg] = [],
        departure: Double? = 600,
        arrival: Double? = 1_800,
        timeZone: TimeZone? = nil
    ) -> TransitPresentation {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return TransitPresentation(
            route: TravelRoute(
                mode: .transit, geometry: [], duration: 1_200, distance: nil, legs: legs,
                departure: departure.map(date), arrival: arrival.map(date)
            ),
            now: now,
            locale: Locale(identifier: "en_US"),
            calendar: calendar,
            timeZone: timeZone ?? utc
        )
    }

    /// ICU separates numbers and units with various kinds of spaces.
    private func plain(_ text: String?) -> String? {
        text?.components(separatedBy: .whitespaces).joined(separator: " ")
    }

    private func wait(_ seconds: Double) -> String {
        switch present(departure: seconds).departure {
        case .passed: "passed"
        case .now: "now"
        case .later(let text): plain(text)!
        case nil: "none"
        }
    }

    func testDeparture_boundaries() {
        let cases: [(Double, String)] = [
            (-3_600, "passed"), (-60, "passed"), (-59, "now"), (0, "now"), (59, "now"),
            (60, "1 min"), (119, "1 min"), (12 * 60 + 59, "12 min")
        ]
        for (seconds, expected) in cases {
            XCTAssertEqual(wait(seconds), expected, "\(seconds) s")
        }
    }

    func testTimes_omitTheDayOnlyToday() {
        XCTAssertEqual(plain(present().times), "12:10 PM – 12:30 PM")

        let tomorrow = plain(present(departure: 86_400, arrival: 87_000).times) ?? ""
        XCTAssertEqual(tomorrow.components(separatedBy: "Dec 30, 2026").count, 3, tomorrow)

        // 12:10 UTC is already 30 December at UTC+14, as is the current time.
        let ahead = present(timeZone: TimeZone(secondsFromGMT: 14 * 3_600)).times ?? ""
        XCTAssertFalse(ahead.contains("Dec"), ahead)
        // Only the arrival falls on the next day.
        let overnight = plain(present(departure: 600, arrival: 13 * 3_600).times) ?? ""
        XCTAssertTrue(overnight.hasPrefix("12:10 PM – Dec 30, 2026"), overnight)
    }

    func testTimes_withoutDates_areNil() {
        let none = present(departure: nil, arrival: nil)
        XCTAssertNil(none.times)
        XCTAssertNil(none.departure)
        XCTAssertNil(present(arrival: nil).times)
    }

    func testTransfers_countRidesOnly() {
        let walk = leg(.walk, line: nil)
        XCTAssertNil(present().transfers)
        XCTAssertNil(present([walk]).transfers)
        XCTAssertEqual(present([walk, leg(), walk]).transfers, "No transfers")
        XCTAssertEqual(present([leg(), walk, leg(.tram)]).transfers, "1 transfer")
        XCTAssertEqual(present([leg(), leg(.tram), leg(.subway)]).transfers, "2 transfers")
    }

    func testLegs_titlesStopsAndTimes() throws {
        let legs = present([
            leg(.walk, line: nil, from: nil, duration: 290),
            leg(headsign: "Centre"),
            leg(.tram, line: "", headsign: "", to: nil)
        ]).legs

        XCTAssertEqual(legs.map(\.id), [0, 1, 2])
        XCTAssertEqual(legs.map { plain($0.title) }, ["Walk, 5 min", "Bus 24", "Tram"])
        XCTAssertEqual(legs.map { plain($0.shortTitle) }, ["5 min", "24", "Tram"])
        XCTAssertEqual(legs.map(\.stops), ["Start to B", "A to B", "A to Destination"])
        XCTAssertEqual(legs.map(\.headsign), [nil, "Toward Centre", nil])
        XCTAssertEqual(plain(legs.first?.times), "12:10 PM – 12:15 PM")
    }

    func testLegLength_isAtLeastOneMinute() {
        for duration in [0, 10, -50, .nan] {
            let title = present([leg(.walk, line: nil, duration: duration)]).legs.first?.shortTitle
            XCTAssertEqual(plain(title), "1 min", "\(duration)")
        }
    }

    func testTimetableOnly_needsEveryLegWithoutLiveData() {
        XCTAssertFalse(present().isTimetableOnly)
        XCTAssertTrue(present([leg(), leg()]).isTimetableOnly)
        XCTAssertFalse(present([leg(), leg(live: true)]).isTimetableOnly)
    }

    func testAccessibilitySummary_isOneSentence() {
        let transit = present([leg(.walk, line: nil), leg(), leg(.subway, line: "M1")])

        XCTAssertEqual(plain(transit.accessibilitySummary), "Walk, 5 min, then Bus 24, then Metro M1")
    }

    func testKinds_haveTitlesAndExistingSymbols() {
        let kinds: [TransitLeg.Kind] = [.walk, .bus, .trolleybus, .tram, .subway, .rail, .ferry, .other]

        XCTAssertEqual(Set(kinds.map(\.title)).count, kinds.count)
        for kind in kinds {
            XCTAssertFalse(kind.systemImages.isEmpty)
            for name in kind.systemImages {
                XCTAssertNotNil(UIImage(systemName: name), name)
            }
        }
    }

    // MARK: Stop time zones

    private func zone(_ identifier: String) -> TimeZone { TimeZone(identifier: identifier)! }

    private func zonedLeg(_ from: TimeZone?, _ to: TimeZone?) -> TransitLeg {
        var leg = leg()
        leg.departureTimeZone = from
        leg.arrivalTimeZone = to
        return leg
    }

    func testZone_isLabelledOnlyWhenTheOffsetDiffers() {
        let newYork = present([zonedLeg(zone("America/New_York"), zone("America/New_York"))])
        XCTAssertEqual(plain(newYork.legs.first?.times), "7:10 AM EST – 7:15 AM EST")
        XCTAssertEqual(plain(newYork.times), "7:10 AM EST – 7:30 AM EST")

        // Another zone with the same offset as the injected one.
        let helsinki = present(
            [zonedLeg(zone("Europe/Helsinki"), zone("Europe/Helsinki"))],
            timeZone: zone("Europe/Kyiv")
        )
        XCTAssertEqual(plain(helsinki.times), "2:10 PM – 2:30 PM")
        XCTAssertEqual(plain(helsinki.legs.first?.times), "2:10 PM – 2:15 PM")
    }

    func testZone_missingUsesTheInjectedOne() {
        let transit = present([zonedLeg(nil, nil)], timeZone: zone("America/New_York"))

        XCTAssertEqual(plain(transit.times), "7:10 AM – 7:30 AM")
        XCTAssertEqual(plain(transit.legs.first?.times), "7:10 AM – 7:15 AM")
    }

    func testZone_oneLegShowsEachEndInItsOwnZone() {
        let transit = present([zonedLeg(zone("America/New_York"), nil)])

        XCTAssertEqual(plain(transit.legs.first?.times), "7:10 AM EST – 12:15 PM")
    }

    func testZone_journeyUsesFirstDepartureAndLastArrivalZones() {
        let tokyo = zone("Asia/Tokyo")
        let newYork = zone("America/New_York")

        let transit = present([zonedLeg(newYork, tokyo), zonedLeg(tokyo, nil)])

        XCTAssertEqual(plain(transit.departureTime), "7:10 AM EST")
        XCTAssertEqual(plain(transit.arrivalTime), "12:30 PM")
        XCTAssertEqual(plain(transit.times), "7:10 AM EST – 12:30 PM")
    }

    func testZone_todayOnDeviceButAnotherDayAtTheStop_showsTheDate() {
        // Now is 21:00 on 29 December in Tokyo, departure is 01:00 on the 30th.
        let tokyo = zone("Asia/Tokyo")

        let transit = present([zonedLeg(tokyo, tokyo)], departure: 4 * 3_600, arrival: 5 * 3_600)

        let text = plain(transit.departureTime) ?? ""
        XCTAssertTrue(text.hasPrefix("Dec 30, 2026") && text.contains("1:00 AM GMT+9"), text)
    }

    // MARK: Announcement

    private func announce(_ route: TravelRoute) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return plain(RouteState.loaded(route).announcement(
            now: now, locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc
        ))
    }

    private func announced(_ mode: TravelMode, departure: Date?, arrival: Date?) -> TravelRoute {
        TravelRoute(
            mode: mode, geometry: [], duration: 1_200, distance: nil,
            departure: departure, arrival: arrival
        )
    }

    func testAnnouncement_transitIncludesDepartureAndArrival() {
        let route = announced(.transit, departure: date(600), arrival: date(1_800))

        XCTAssertEqual(
            announce(route),
            "Public transport route. About 20 min. Departs 12:10 PM, arrives 12:30 PM."
        )
    }

    func testAnnouncement_usesStopZones() {
        let route = TravelRoute(
            mode: .transit, geometry: [], duration: 1_200, distance: nil,
            legs: [zonedLeg(zone("America/New_York"), zone("America/New_York"))],
            departure: date(600), arrival: date(1_800)
        )

        XCTAssertEqual(
            announce(route),
            "Public transport route. About 20 min. Departs 7:10 AM EST, arrives 7:30 AM EST."
        )
    }

    func testAnnouncement_withoutBothTimesOrOtherModes_isTheSummaryOnly() {
        for (departure, arrival) in [(nil, nil), (date(600), nil), (nil, date(1_800))] as [(Date?, Date?)] {
            XCTAssertEqual(
                announce(announced(.transit, departure: departure, arrival: arrival)),
                "Public transport route. About 20 min"
            )
        }
        for (mode, title) in [(TravelMode.walking, "Walking"), (.driving, "Car")] {
            XCTAssertEqual(
                announce(announced(mode, departure: date(600), arrival: date(1_800))),
                "\(title) route. About 20 min"
            )
        }
    }
}
