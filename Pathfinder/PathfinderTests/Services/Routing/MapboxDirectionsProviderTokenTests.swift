import Synchronization
import XCTest
@testable import Pathfinder

/// Answers each request with the next status. The last one repeats.
private nonisolated final class StatusSequenceLoader: HTTPDataLoading, Sendable {
    private let statuses: [Int]
    private let recorded = Mutex<[URLRequest]>([])

    init(_ statuses: [Int]) { self.statuses = statuses }

    var usedTokens: [String] {
        recorded.withLock { $0 }.compactMap { request in
            URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "access_token" }?.value
        }
    }

    func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let index = recorded.withLock {
            $0.append(request)
            return $0.count - 1
        }
        let status = statuses[min(index, statuses.count - 1)]
        let body = #"{"code":"Ok","routes":[{"geometry":{"coordinates":[[1,2]]},"duration":1}]}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

/// Fixed answers for the first token and for its replacement.
private final class ScriptedMapboxTokens: MapboxTokenProviding {
    let currentToken: String? = nil
    var first: Result<String, MapboxTokenError> = .success("pk.old")
    var replacement: Result<String, MapboxTokenError> = .success("pk.new")
    private(set) var calls = 0
    private(set) var rejected: [String] = []

    func prefetch() {}

    func token() async throws -> String {
        calls += 1
        return try first.get()
    }

    func token(replacing rejected: String) async throws -> String {
        self.rejected.append(rejected)
        return try replacement.get()
    }
}

@MainActor
final class MapboxDirectionsProviderTokenTests: XCTestCase {

    private var tokens: ScriptedMapboxTokens!

    override func setUp() async throws {
        tokens = ScriptedMapboxTokens()
    }

    private func route(
        _ loader: StatusSequenceLoader,
        from origin: GeoPoint = .home,
        to destination: GeoPoint = .work,
        mode: TravelMode = .walking
    ) async -> RouteError? {
        do {
            _ = try await MapboxDirectionsProvider(session: loader, tokens: tokens)
                .route(from: origin, to: destination, mode: mode)
            return nil
        } catch {
            XCTAssertTrue(error is RouteError, "\(type(of: error))")
            return error as? RouteError
        }
    }

    func testRejectedToken_withANewOne_retriesOnceAndSucceeds() async {
        for status in [401, 403] {
            tokens = ScriptedMapboxTokens()
            let loader = StatusSequenceLoader([status, 200])

            let error = await route(loader)

            XCTAssertNil(error, "\(status)")
            XCTAssertEqual(loader.usedTokens, ["pk.old", "pk.new"])
            XCTAssertEqual(tokens.rejected, ["pk.old"])
        }
    }

    func testRejectedToken_withNoOtherOne_doesNotRetry() async {
        for status in [401, 403] {
            tokens = ScriptedMapboxTokens()
            tokens.replacement = .success("pk.old")
            let loader = StatusSequenceLoader([status])

            let error = await route(loader)

            XCTAssertEqual(error, .notConfigured)
            XCTAssertEqual(loader.usedTokens, ["pk.old"])
        }
    }

    func testBothTokensRejected_stopsAfterOneRetry() async {
        for status in [401, 403] {
            tokens = ScriptedMapboxTokens()
            let loader = StatusSequenceLoader([status])

            let error = await route(loader)

            XCTAssertEqual(error, .notConfigured)
            XCTAssertEqual(loader.usedTokens, ["pk.old", "pk.new"])
            XCTAssertEqual(tokens.rejected, ["pk.old"])
        }
    }

    func testRetryAnswer_isParsedLikeAnyOther() async {
        let error = await route(StatusSequenceLoader([401, 429]))

        XCTAssertEqual(error, .rateLimited)
    }

    /// The first rejection stands when no replacement can be fetched.
    func testReplacementFailure_keepsTheRejection() async {
        tokens.replacement = .failure(.network)
        let loader = StatusSequenceLoader([401])

        let error = await route(loader)

        XCTAssertEqual(error, .notConfigured)
        XCTAssertEqual(loader.usedTokens, ["pk.old"])
    }

    func testOtherStatuses_askForNoReplacement() async {
        for status in [200, 429, 500] {
            _ = await route(StatusSequenceLoader([status]))
        }

        XCTAssertEqual(tokens.rejected, [])
    }

    func testTokenErrors_mapToRouteErrorsAndSendNothing() async {
        for (tokenError, expected) in [
            (MapboxTokenError.cancelled, RouteError.cancelled),
            (.network, .network),
            (.notConfigured, .notConfigured)
        ] {
            tokens.first = .failure(tokenError)
            let loader = StatusSequenceLoader([200])

            let error = await route(loader)

            XCTAssertEqual(error, expected)
            XCTAssertEqual(loader.usedTokens, [])
        }
    }

    func testCancelledWhileWaitingForTheToken_isCancelledAndSendsNothing() async {
        let gated = GatedMapboxTokens()
        let loader = StatusSequenceLoader([200])
        let provider = MapboxDirectionsProvider(session: loader, tokens: gated)
        let task = Task { try await provider.route(from: .home, to: .work, mode: .walking) }
        let waiting = await eventually { gated.pendingCount == 1 }
        XCTAssertTrue(waiting)

        task.cancel()
        // The token arrives although the caller gave up.
        gated.answer(.success("pk.old"))

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? RouteError, .cancelled)
        }
        XCTAssertEqual(loader.usedTokens, [])
    }

    func testCancelledWhileWaitingForTheReplacement_isCancelledWithoutRetry() async {
        let gated = GatedMapboxTokens(current: "pk.old")
        let loader = StatusSequenceLoader([401, 200])
        let provider = MapboxDirectionsProvider(session: loader, tokens: gated)
        let task = Task { try await provider.route(from: .home, to: .work, mode: .walking) }
        let waiting = await eventually { gated.pendingCount == 1 }
        XCTAssertTrue(waiting)

        task.cancel()
        gated.answer(.success("pk.new"))

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? RouteError, .cancelled)
        }
        XCTAssertEqual(loader.usedTokens, ["pk.old"])
    }

    func testInvalidRequest_asksForNoTokenAndSendsNothing() async {
        let loader = StatusSequenceLoader([200])
        let bad = GeoPoint(latitude: 91, longitude: 0)

        let badOrigin = await route(loader, from: bad)
        let badDestination = await route(loader, to: bad)
        let transit = await route(loader, mode: .transit)

        XCTAssertEqual(badOrigin, .invalidRequest)
        XCTAssertEqual(badDestination, .invalidRequest)
        XCTAssertEqual(transit, .transitUnavailable)
        XCTAssertEqual(tokens.calls, 0)
        XCTAssertEqual(loader.usedTokens, [])
    }
}
