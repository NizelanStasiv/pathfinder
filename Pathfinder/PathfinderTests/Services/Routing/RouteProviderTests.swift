import XCTest
@testable import Pathfinder

@MainActor
private final class SpyRouteProvider: RouteProviding {
    var result: Result<TravelRoute, RouteError> = .success(
        TravelRoute(mode: .walking, geometry: [.home, .work], duration: 1, distance: 2)
    )
    private(set) var modes: [TravelMode] = []

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        modes.append(mode)
        return try result.get()
    }
}

/// `RouteProvider` and `RouteError` mapping.
@MainActor
final class RouteProviderTests: XCTestCase {

    private func error(of provider: any RouteProviding, mode: TravelMode) async -> RouteError? {
        do {
            _ = try await provider.route(from: .home, to: .work, mode: mode)
            return nil
        } catch {
            return error as? RouteError
        }
    }

    func testRouteProvider_picksProviderByMode() async throws {
        let directions = SpyRouteProvider()
        let transit = SpyRouteProvider()
        let provider = RouteProvider(directions: directions, transit: transit)

        for mode in TravelMode.allCases {
            _ = try await provider.route(from: .home, to: .work, mode: mode)
        }

        XCTAssertEqual(directions.modes, [.walking, .driving])
        XCTAssertEqual(transit.modes, [.transit])
    }

    func testRouteProvider_transitFailure_neverFallsBackToDirections() async {
        let directions = SpyRouteProvider()
        let loader = FakeHTTPLoader(.http(status: 404, body: ""))
        let provider = RouteProvider(
            directions: directions,
            transit: TransitousDirectionsProvider(session: loader, appVersion: "1")
        )

        let actual = await error(of: provider, mode: .transit)

        XCTAssertEqual(actual, .transitUnavailable)
        XCTAssertTrue(directions.modes.isEmpty)
        XCTAssertEqual(loader.requests.count, 1)
    }

    func testRouteProvider_passesErrorsThrough() async {
        let directions = SpyRouteProvider()
        directions.result = .failure(.rateLimited)

        let actual = await error(of: RouteProvider(directions: directions, transit: directions), mode: .driving)

        XCTAssertEqual(actual, .rateLimited)
    }

    func testRouteError_mapsForeignErrors() {
        let cases: [(any Error, RouteError)] = [
            (RouteError.noRoute, .noRoute),
            (CancellationError(), .cancelled),
            (URLError(.cancelled), .cancelled),
            (URLError(.timedOut), .network),
            (NSError(domain: "x", code: 1, userInfo: [NSUnderlyingErrorKey: URLError(.timedOut) as NSError]), .network),
            (NSError(domain: "x", code: 1), .unknown)
        ]
        for (thrown, expected) in cases {
            XCTAssertEqual(RouteError(thrown), expected, "\(thrown)")
        }
    }
}
