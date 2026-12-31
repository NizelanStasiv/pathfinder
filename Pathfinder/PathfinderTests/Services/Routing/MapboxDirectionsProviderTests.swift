import Synchronization
import XCTest
@testable import Pathfinder

/// Answers from memory: nothing reaches the network.
nonisolated final class FakeHTTPLoader: HTTPDataLoading, Sendable {
    enum Reply: Sendable {
        case http(status: Int, body: String)
        case nonHTTP
        case failure(URLError.Code)
        /// Suspends until the calling task is cancelled.
        case hang
        /// Waits for cancellation, then answers with a valid route anyway.
        case answerAfterCancel(String)
    }

    private let reply: Reply
    private let recorded = Mutex<[URLRequest]>([])

    init(_ reply: Reply) { self.reply = reply }

    var requests: [URLRequest] { recorded.withLock { $0 } }

    func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        recorded.withLock { $0.append(request) }
        let url = request.url!
        func response(_ status: Int) -> URLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        }
        switch reply {
        case .http(let status, let body):
            return (Data(body.utf8), response(status))
        case .nonHTTP:
            return (Data(), URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        case .failure(let code):
            throw URLError(code, userInfo: [NSURLErrorFailingURLErrorKey: url])
        case .hang:
            try await Task.sleep(for: .seconds(60))
            throw URLError(.timedOut)
        case .answerAfterCancel(let body):
            while !Task.isCancelled { await Task.yield() }
            return (Data(body.utf8), response(200))
        }
    }
}

final class FixedMapboxTokens: MapboxTokenProviding {
    let currentToken: String?

    init(_ token: String?) { currentToken = token }

    func prefetch() {}

    func token() async throws -> String {
        guard let currentToken else { throw MapboxTokenError.notConfigured }
        return currentToken
    }

    func token(replacing rejected: String) async throws -> String { try await token() }
}

@MainActor
final class MapboxDirectionsProviderTests: XCTestCase {

    private let token = "test-token"
    private let okBody = """
    {"code":"Ok","routes":[{"geometry":{"coordinates":[[30.5,50.4],[30.6,50.5,120]]},"duration":600.5,"distance":1234.5}]}
    """

    private func provider(_ loader: FakeHTTPLoader, token: String? = "test-token") -> MapboxDirectionsProvider {
        MapboxDirectionsProvider(session: loader, tokens: FixedMapboxTokens(token))
    }

    private func assertFails(
        _ expected: RouteError,
        reply: FakeHTTPLoader.Reply,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await provider(FakeHTTPLoader(reply)).route(from: .home, to: .work, mode: .walking)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? RouteError, expected, file: file, line: line)
            assertNoSecrets(in: error, file: file, line: line)
        }
    }

    private func assertNoSecrets(in error: any Error, file: StaticString = #filePath, line: UInt = #line) {
        let texts = [
            String(describing: error), String(reflecting: error), error.localizedDescription,
            "\((error as NSError).userInfo)", (error as? RouteError)?.message ?? ""
        ]
        for text in texts {
            for secret in [token, "access_token", "api.mapbox.com", "https://"] {
                XCTAssertFalse(text.contains(secret), "Error text contains \(secret)", file: file, line: line)
            }
        }
    }

    func testRoute_withUnusableToken_isNotConfiguredAndSendsNothing() async {
        let loader = FakeHTTPLoader(.http(status: 200, body: okBody))
        do {
            _ = try await provider(loader, token: nil).route(from: .home, to: .work, mode: .walking)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? RouteError, .notConfigured)
        }
        XCTAssertTrue(loader.requests.isEmpty)
    }

    func testRoute_requestUsesProfileCoordinateOrderAndSixDecimals() async throws {
        let origin = GeoPoint(latitude: 50.123456789, longitude: 30.5)
        let destination = GeoPoint(latitude: -33.9, longitude: -151.2000004)
        for (mode, profile) in [(TravelMode.walking, "walking"), (.driving, "driving-traffic")] {
            let loader = FakeHTTPLoader(.http(status: 200, body: okBody))

            _ = try await provider(loader, token: "test-token").route(from: origin, to: destination, mode: mode)

            XCTAssertEqual(loader.requests.count, 1)
            let request = try XCTUnwrap(loader.requests.first)
            let components = try XCTUnwrap(URLComponents(url: XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.scheme, "https")
            XCTAssertEqual(components.host, "api.mapbox.com")
            XCTAssertEqual(
                components.path,
                "/directions/v5/mapbox/\(profile)/30.500000,50.123457;-151.200000,-33.900000"
            )
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
            XCTAssertEqual(query, ["geometries": "geojson", "overview": "full", "access_token": "test-token"])
            XCTAssertEqual(request.timeoutInterval, 15)
        }
    }

    func testRoute_success_mapsGeometryDurationAndDistance() async throws {
        let route = try await provider(FakeHTTPLoader(.http(status: 200, body: okBody)))
            .route(from: .home, to: .work, mode: .driving)

        XCTAssertEqual(route, TravelRoute(
            mode: .driving,
            geometry: [GeoPoint(latitude: 50.4, longitude: 30.5), GeoPoint(latitude: 50.5, longitude: 30.6)],
            duration: 600.5,
            distance: 1234.5
        ))
    }

    func testRoute_successWithoutDistance_hasNilDistance() async throws {
        let body = #"{"code":"Ok","routes":[{"geometry":{"coordinates":[[1,2]]},"duration":1}]}"#

        let route = try await provider(FakeHTTPLoader(.http(status: 200, body: body)))
            .route(from: .home, to: .work, mode: .walking)

        XCTAssertNil(route.distance)
    }

    func testRoute_withTransit_isUnavailableAndSendsNothing() async {
        let loader = FakeHTTPLoader(.http(status: 200, body: okBody))
        do {
            _ = try await provider(loader).route(from: .home, to: .work, mode: .transit)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? RouteError, .transitUnavailable)
        }
        XCTAssertTrue(loader.requests.isEmpty)
    }

    func testRoute_withInvalidPoint_isInvalidRequestAndSendsNothing() async {
        let loader = FakeHTTPLoader(.http(status: 200, body: okBody))
        for bad in [GeoPoint(latitude: .nan, longitude: 0), GeoPoint(latitude: 0, longitude: 181)] {
            for (origin, destination) in [(bad, GeoPoint.work), (GeoPoint.home, bad)] {
                do {
                    _ = try await provider(loader).route(from: origin, to: destination, mode: .walking)
                    XCTFail("Expected an error")
                } catch {
                    XCTAssertEqual(error as? RouteError, .invalidRequest)
                }
            }
        }
        XCTAssertTrue(loader.requests.isEmpty)
    }

    func testRoute_httpStatusErrors() async {
        await assertFails(.notConfigured, reply: .http(status: 401, body: #"{"message":"Not Authorized"}"#))
        await assertFails(.notConfigured, reply: .http(status: 403, body: ""))
        await assertFails(.rateLimited, reply: .http(status: 429, body: "slow down"))
        await assertFails(.network, reply: .http(status: 500, body: "<html>"))
        await assertFails(.network, reply: .http(status: 503, body: ""))
    }

    func testRoute_serviceCodes() async {
        await assertFails(.invalidRequest, reply: .http(status: 422, body: #"{"code":"InvalidInput"}"#))
        await assertFails(.noRoute, reply: .http(status: 200, body: #"{"code":"NoRoute","routes":[]}"#))
        await assertFails(.noRoute, reply: .http(status: 200, body: #"{"code":"NoSegment"}"#))
        await assertFails(.unknown, reply: .http(status: 200, body: #"{"code":"ProfileNotFound"}"#))
        await assertFails(.unknown, reply: .http(status: 404, body: okBody))
    }

    func testRoute_okWithoutUsableRoute_isNoRoute() async {
        await assertFails(.noRoute, reply: .http(status: 200, body: #"{"code":"Ok","routes":[]}"#))
        await assertFails(.noRoute, reply: .http(status: 200, body: #"{"code":"Ok"}"#))
        await assertFails(.noRoute, reply: .http(
            status: 200,
            body: #"{"code":"Ok","routes":[{"geometry":{"coordinates":[]},"duration":1}]}"#
        ))
    }

    func testRoute_unreadableBody_isUnknown() async {
        await assertFails(.unknown, reply: .http(
            status: 200,
            body: #"{"code":"Ok","routes":[{"geometry":{"coordinates":[[30.5]]},"duration":1}]}"#
        ))
        await assertFails(.unknown, reply: .http(status: 200, body: "not json"))
        await assertFails(.unknown, reply: .http(status: 200, body: ""))
        await assertFails(.unknown, reply: .nonHTTP)
    }

    func testRoute_transportErrors() async {
        await assertFails(.network, reply: .failure(.timedOut))
        await assertFails(.network, reply: .failure(.notConnectedToInternet))
        await assertFails(.cancelled, reply: .failure(.cancelled))
    }

    func testRoute_cancelledWhileLoading_isCancelled() async {
        for reply in [FakeHTTPLoader.Reply.hang, .answerAfterCancel(okBody)] {
            let loader = FakeHTTPLoader(reply)
            let provider = provider(loader)
            let task = Task { try await provider.route(from: .home, to: .work, mode: .walking) }
            let started = await eventually { !loader.requests.isEmpty }
            XCTAssertTrue(started)

            task.cancel()

            do {
                _ = try await task.value
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertEqual(error as? RouteError, .cancelled)
                assertNoSecrets(in: error)
            }
        }
    }
}
