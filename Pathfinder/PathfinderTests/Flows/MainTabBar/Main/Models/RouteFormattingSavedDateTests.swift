import XCTest
@testable import Pathfinder

@MainActor
final class RouteFormattingSavedDateTests: XCTestCase {

    private let english = Locale(identifier: "en_GB")
    private let ukrainian = Locale(identifier: "uk_UA")
    private let calendar = Calendar(identifier: .gregorian)
    private let utc = TimeZone(identifier: "UTC")!
    private let kyiv = TimeZone(identifier: "Europe/Kyiv")!
    /// 2 January 2020, 12:30 UTC.
    private let old = Date(timeIntervalSince1970: 1_577_968_200)

    private func text(_ date: Date, _ locale: Locale, _ zone: TimeZone) -> String {
        RouteFormatting.savedDate(date, locale: locale, calendar: calendar, timeZone: zone)
    }

    /// The formatter is cached, so every change of a setting must replace it.
    func testAlternatingLocalesAndTimeZones() {
        for _ in 0..<2 {
            let inUTC = text(old, english, utc)
            XCTAssertTrue(inUTC.contains("Jan") && inUTC.contains("2020"), inUTC)
            XCTAssertTrue(inUTC.contains("12:30"), inUTC)
            XCTAssertTrue(text(old, english, kyiv).contains("14:30"))
            let localized = text(old, ukrainian, kyiv)
            XCTAssertTrue(localized.contains("січ") && localized.contains("14:30"), localized)
            XCTAssertTrue(text(old, ukrainian, utc).contains("12:30"))
        }
    }

    func testHourCycle_isRespected() {
        var components = Locale.Components(identifier: "en_GB")
        components.hourCycle = .oneToTwelve
        let twelveHour = Locale(components: components)

        XCTAssertTrue(text(old, english, utc).contains("12:30"))
        let afternoon = old.addingTimeInterval(3_600)
        XCTAssertTrue(text(afternoon, english, utc).contains("13:30"))
        XCTAssertTrue(text(afternoon, twelveHour, utc).contains("1:30"))
        XCTAssertFalse(text(afternoon, twelveHour, utc).contains("13:30"))
        XCTAssertTrue(text(afternoon, english, utc).contains("13:30"))
    }

    func testTodayAndYesterday() {
        var calendar = calendar
        calendar.timeZone = utc
        let noon = calendar.startOfDay(for: .now).addingTimeInterval(12 * 3_600)
        let yesterday = noon.addingTimeInterval(-86_400)

        XCTAssertTrue(text(noon, english, utc).contains("Today"), text(noon, english, utc))
        XCTAssertTrue(text(yesterday, english, utc).contains("Yesterday"), text(yesterday, english, utc))
        XCTAssertTrue(text(noon, ukrainian, utc).lowercased().contains("сьогодні"))
        XCTAssertTrue(text(yesterday, ukrainian, utc).lowercased().contains("чора"), text(yesterday, ukrainian, utc))
        XCTAssertFalse(text(old, english, utc).contains("Today"))
    }
}
