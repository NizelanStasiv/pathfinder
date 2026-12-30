import XCTest
@testable import Pathfinder

/// Route formatting, travel mode labels and error messages.
@MainActor
final class MainScreenTextTests: XCTestCase {

    private let english = Locale(identifier: "en_US")
    private let ukrainian = Locale(identifier: "uk_UA")

    /// ICU separates numbers and units with various kinds of spaces.
    private func plain(_ text: String) -> String {
        text.components(separatedBy: .whitespaces).joined(separator: " ")
    }

    private func time(_ seconds: Double, _ locale: Locale) -> String {
        plain(RouteFormatting.travelTime(seconds, locale: locale))
    }

    func testTravelTime_underAMinuteAndUnusableValues() {
        for seconds in [0, 1, 59.9, -100, .nan, .infinity] {
            XCTAssertEqual(time(seconds, english), "Less than 1 min", "\(seconds)")
        }
    }

    func testTravelTime_minutes() {
        XCTAssertEqual(time(60, english), "About 1 min")
        XCTAssertEqual(time(29 * 60, english), "About 29 min")
        XCTAssertEqual(time(29 * 60 + 29, english), "About 29 min")
        XCTAssertTrue(time(29 * 60, ukrainian).hasSuffix("29 хв"), time(29 * 60, ukrainian))
    }

    func testTravelTime_overAnHour() {
        let text = time(3_900, english)
        XCTAssertTrue(text.contains("1 hr") && text.contains("5 min"), text)
        let localized = time(3_900, ukrainian)
        XCTAssertTrue(localized.contains("1 год") && localized.contains("5 хв"), localized)
    }

    func testTravelTime_roundingUpToAnHour_showsHour() {
        let text = time(3_599, english)
        XCTAssertTrue(text.contains("1 hr") && !text.contains("60"), text)
    }

    func testDistanceAndArea_followLocale() {
        XCTAssertTrue(RouteFormatting.distance(16_093, locale: english).contains("mi"))
        XCTAssertTrue(RouteFormatting.distance(16_093, locale: ukrainian).contains("км"))
        XCTAssertTrue(RouteFormatting.area(100, locale: ukrainian).contains("км"))
        XCTAssertTrue(RouteFormatting.area(100, locale: english).contains("mi"))
    }

    func testTravelModes_orderTitlesAndIcons() {
        XCTAssertEqual(TravelMode.allCases, [.walking, .driving, .transit])
        XCTAssertEqual(TravelMode.allCases.map(\.title), ["Walking", "Car", "Public transport"])
        XCTAssertEqual(TravelMode.allCases.map(\.systemImage), ["figure.walk", "car.fill", "bus.fill"])
        for mode in TravelMode.allCases {
            XCTAssertNotNil(UIImage(systemName: mode.systemImage), mode.systemImage)
        }
    }

    func testRouteErrorMessages_areDistinctAndSilentWhenCancelled() {
        let errors: [RouteError] = [
            .notConfigured, .network, .noRoute, .transitUnavailable, .rateLimited, .invalidRequest, .unknown
        ]
        let messages = errors.compactMap(\.message)

        XCTAssertNil(RouteError.cancelled.message)
        XCTAssertEqual(messages.count, errors.count)
        XCTAssertEqual(Set(messages).count, errors.count)
        XCTAssertFalse(messages.contains(""))
    }

    func testOfflineErrorMessages_areDistinctAndSilentWhenCancelled() {
        let errors: [OfflineMapError] = [
            .invalidBounds, .regionTooLarge, .tileLimitExceeded, .downloadInProgress, .network, .storage, .unknown
        ]
        let messages = errors.compactMap(\.message)

        XCTAssertNil(OfflineMapError.cancelled.message)
        XCTAssertEqual(messages.count, errors.count)
        XCTAssertEqual(Set(messages).count, errors.count)
        XCTAssertFalse(messages.contains(""))
    }

    func testAnnouncement_onlyForLoadedAndFailedRoutes() {
        for state in [RouteState.idle, .waitingForLocation, .loading, .failed(.cancelled)] {
            XCTAssertNil(state.announcement, "\(state)")
        }
        XCTAssertEqual(RouteState.failed(.noRoute).announcement, RouteError.noRoute.message)
        for mode in TravelMode.allCases {
            let route = TravelRoute(mode: mode, geometry: [], duration: 600, distance: nil)
            XCTAssertEqual(
                RouteState.loaded(route).announcement,
                "\(mode.title) route. \(RouteFormatting.travelTime(600))"
            )
        }
    }

    func testAnnouncement_ofALockedTransitRoute_namesTheFreeCitiesAndThePlan() {
        let message = RouteState.transitLockedMessage

        XCTAssertEqual(RouteState.transitLocked.announcement, message)
        for part in ["Kyiv", "New York", "Pathfinder Pro"] {
            XCTAssertTrue(message.contains(part), message)
        }
    }

    func testDeletionAndListMessages_differFromDownloadOnesAndAreSilentWhenCancelled() {
        XCTAssertNil(OfflineMapError.cancelled.deletionMessage)
        XCTAssertNil(OfflineMapError.cancelled.listMessage)
        for error in [OfflineMapError.network, .storage, .unknown] {
            XCTAssertEqual(error.deletionMessage, "This offline map couldn't be deleted. Try again.")
            XCTAssertEqual(error.listMessage, "Your offline maps couldn't be loaded. Try again.")
        }
    }
}
