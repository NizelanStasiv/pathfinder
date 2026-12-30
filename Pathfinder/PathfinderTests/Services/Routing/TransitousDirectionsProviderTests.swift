import XCTest
@testable import Pathfinder

/// The request and the response handling. Nothing reaches the network.
@MainActor
final class TransitousDirectionsProviderTests: XCTestCase {

    private typealias Fixtures = TransitousFixtures

    private func provider(_ loader: FakeHTTPLoader) -> TransitousDirectionsProvider {
        TransitousDirectionsProvider(session: loader, appVersion: "9.9")
    }

    private var okBody: String {
        String(decoding: Fixtures.body([Fixtures.itinerary()]), as: UTF8.self)
    }

    private func assertFails(
        _ expected: RouteError,
        reply: FakeHTTPLoader.Reply,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let loader = FakeHTTPLoader(reply)
        do {
            _ = try await provider(loader).route(from: .home, to: .work, mode: .transit)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? RouteError, expected, file: file, line: line)
            let text = "\(String(reflecting: error)) \(error.localizedDescription) \((error as NSError).userInfo)"
            for secret in ["transitous.org", "50.450000", "fromPlace"] {
                XCTAssertFalse(text.contains(secret), "Error text holds \(secret)", file: file, line: line)
            }
        }
        XCTAssertEqual(loader.requests.count, 1, "One request, no retry", file: file, line: line)
    }

    func testRequest_hasLatitudeFirstSixDecimalsAndIdentifyingUserAgent() async throws {
        let loader = FakeHTTPLoader(.http(status: 200, body: okBody))

        _ = try await provider(loader).route(
            from: GeoPoint(latitude: 50.123456789, longitude: 30.5),
            to: GeoPoint(latitude: -33.9, longitude: -151.2000004),
            mode: .transit
        )

        XCTAssertEqual(loader.requests.count, 1)
        let request = try XCTUnwrap(loader.requests.first)
        let components = try XCTUnwrap(URLComponents(url: XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "api.transitous.org")
        XCTAssertEqual(components.path, "/api/v5/plan")
        XCTAssertEqual(components.queryItems, [
            URLQueryItem(name: "fromPlace", value: "50.123457,30.500000"),
            URLQueryItem(name: "toPlace", value: "-33.900000,-151.200000")
        ])
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "User-Agent"),
            "Pathfinder/9.9 (https://github.com/NizelanStasiv/pathfinder)"
        )
        XCTAssertEqual(request.timeoutInterval, 20)
    }

    func testRequest_defaultAndMissingVersion() async throws {
        let bundled = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        let first = FakeHTTPLoader(.http(status: 200, body: okBody))
        let second = FakeHTTPLoader(.http(status: 200, body: okBody))

        _ = try await TransitousDirectionsProvider(session: first).route(from: .home, to: .work, mode: .transit)
        _ = try await TransitousDirectionsProvider(session: second, appVersion: nil)
            .route(from: .home, to: .work, mode: .transit)

        for (loader, version) in [(first, bundled), (second, "unknown")] {
            XCTAssertEqual(
                loader.requests.first?.value(forHTTPHeaderField: "User-Agent"),
                "Pathfinder/\(version) (https://github.com/NizelanStasiv/pathfinder)"
            )
        }
    }

    func testOtherModesAndInvalidPoints_sendNothing() async {
        let loader = FakeHTTPLoader(.http(status: 200, body: okBody))
        let bad = GeoPoint(latitude: .nan, longitude: 0)
        let cases: [(GeoPoint, GeoPoint, TravelMode, RouteError)] = [
            (.home, .work, .walking, .unknown),
            (.home, .work, .driving, .unknown),
            (bad, .work, .transit, .invalidRequest),
            (.home, bad, .transit, .invalidRequest)
        ]
        for (origin, destination, mode, expected) in cases {
            do {
                _ = try await provider(loader).route(from: origin, to: destination, mode: mode)
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? RouteError, expected)
            }
        }
        XCTAssertTrue(loader.requests.isEmpty)
    }

    func testStatusCodes() async {
        let cases: [(Int, RouteError)] = [
            (400, .invalidRequest), (422, .invalidRequest),
            (401, .notConfigured), (403, .notConfigured),
            (404, .transitUnavailable), (429, .rateLimited),
            (500, .network), (502, .network), (503, .network),
            (302, .unknown), (418, .unknown)
        ]
        for (status, expected) in cases {
            await assertFails(expected, reply: .http(status: status, body: okBody))
        }
    }

    func testSuccessStatusWithoutJourney_isTransitUnavailable() async {
        for body in ["", "  \n", "too close", "[]", #"{"itineraries":[]}"#, " \n{\"itineraries\":[]}"] {
            await assertFails(.transitUnavailable, reply: .http(status: 200, body: body))
        }
    }

    func testUnreadableJSON_isUnknown() async {
        for body in ["{}", #"{"itineraries":{}}"#, #"{"error":"x"}"#, #"{"itineraries":["#] {
            await assertFails(.unknown, reply: .http(status: 200, body: body))
        }
        await assertFails(.unknown, reply: .nonHTTP)
    }

    func testOversizedBody_isUnknown() async {
        let body = "{\"itineraries\":[]," + String(repeating: " ", count: 5_000_000) + "\"a\":1}"

        await assertFails(.unknown, reply: .http(status: 200, body: body))
    }

    func testTransportErrors() async {
        await assertFails(.network, reply: .failure(.timedOut))
        await assertFails(.network, reply: .failure(.notConnectedToInternet))
        await assertFails(.cancelled, reply: .failure(.cancelled))
    }

    func testCancelledWhileLoading_isCancelledAfterOneRequest() async {
        for reply in [FakeHTTPLoader.Reply.hang, .answerAfterCancel(okBody)] {
            let loader = FakeHTTPLoader(reply)
            let provider = provider(loader)
            let task = Task { try await provider.route(from: .home, to: .work, mode: .transit) }
            let started = await eventually { !loader.requests.isEmpty }
            XCTAssertTrue(started)

            task.cancel()

            do {
                _ = try await task.value
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertEqual(error as? RouteError, .cancelled)
            }
            XCTAssertEqual(loader.requests.count, 1)
        }
    }

    func testAttributionLink_pointsAtTheSources() {
        XCTAssertEqual(TransitousAttribution.sourcesURL?.absoluteString, "https://transitous.org/sources/")
    }
}
