import XCTest
@testable import Pathfinder

/// Every provider here records `apply`, so the global SDK token is never set.
@MainActor
final class CachingMapboxTokenProviderTests: XCTestCase {

    private let suiteName = "CachingMapboxTokenProviderTests"
    private var defaults: UserDefaults!
    private var fetcher: FakeTokenFetcher!
    private var applied: [String] = []

    override func setUp() async throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        fetcher = FakeTokenFetcher()
        applied = []
    }

    override func tearDown() async throws {
        for index in 0..<fetcher.calls {
            fetcher.answer(index, with: .failure(MapboxTokenError.network))
        }
        defaults.removePersistentDomain(forName: suiteName)
    }

    private var cached: String? { defaults.string(forKey: CachingMapboxTokenProvider.cacheKey) }

    private func makeProvider(cached: String? = nil, timeout: Duration = .seconds(60)) -> CachingMapboxTokenProvider {
        if let cached { defaults.set(cached, forKey: CachingMapboxTokenProvider.cacheKey) }
        return CachingMapboxTokenProvider(
            fetcher: fetcher,
            defaults: defaults,
            timeout: timeout,
            apply: { [unowned self] in applied.append($0) }
        )
    }

    /// A call running in the background.
    private final class Caller {
        var hasStarted = false
        var result: Result<String, MapboxTokenError>?
        var task: Task<Void, Never>?
    }

    /// Returns once the caller waits for the shared request.
    private func call(_ operation: @escaping () async throws -> String) async -> Caller {
        let caller = Caller()
        caller.task = Task {
            caller.hasStarted = true
            do {
                caller.result = .success(try await operation())
            } catch {
                XCTAssertTrue(error is MapboxTokenError, "\(type(of: error))")
                caller.result = .failure(error as? MapboxTokenError ?? .network)
            }
        }
        await assertEventually { caller.hasStarted }
        return caller
    }

    private func assertEventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    /// Answers a fetch and waits until the provider has processed it.
    private func answer(_ index: Int, _ result: Result<String, any Error>) async {
        await assertEventually { self.fetcher.isPending(index) }
        fetcher.answer(index, with: result)
        await assertEventually { self.fetcher.returned.contains(index) }
    }

    // MARK: Cache

    func testInit_withoutCache_hasNoTokenAndNeitherAppliesNorFetches() {
        let provider = makeProvider()

        XCTAssertNil(provider.currentToken)
        XCTAssertEqual(applied, [])
        XCTAssertEqual(fetcher.calls, 0)
    }

    func testCacheHit_isAppliedAtInitAndReturnedAtOnceWithOneBackgroundRefresh() async throws {
        let provider = makeProvider(cached: "pk.cached")
        XCTAssertEqual(provider.currentToken, "pk.cached")
        XCTAssertEqual(applied, ["pk.cached"])
        XCTAssertEqual(fetcher.calls, 0)

        // The fetch is unanswered, so these cannot have waited for it.
        let first = try await provider.token()
        let second = try await provider.token()
        XCTAssertEqual(first, "pk.cached")
        XCTAssertEqual(second, "pk.cached")
        await assertEventually { self.fetcher.calls == 1 }

        await answer(0, .success("pk.cached"))
        _ = try await provider.token()
        provider.prefetch()

        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(fetcher.calls, 1, "The calls above add no request")
        let forced = await call { try await provider.token(replacing: "pk.cached") }
        await assertEventually { self.fetcher.calls == 2 }
        await answer(1, .success("pk.cached"))
        await assertEventually { forced.result != nil }
        XCTAssertEqual(fetcher.calls, 2)
        XCTAssertEqual(applied, ["pk.cached"], "An unchanged token is not applied again")
    }

    func testRefresh_rotatedToken_updatesCurrentTokenCacheAndSDK() async {
        let provider = makeProvider(cached: "pk.old")

        provider.prefetch()
        await answer(0, .success("pk.new"))

        await assertEventually { provider.currentToken == "pk.new" }
        XCTAssertEqual(cached, "pk.new")
        XCTAssertEqual(applied, ["pk.old", "pk.new"])
    }

    func testRefreshFailure_keepsTheCachedTokenAndTriesAgainOnTheNextCall() async throws {
        let provider = makeProvider(cached: "pk.old")
        provider.prefetch()
        await answer(0, .failure(MapboxTokenError.network))

        let token = try await provider.token()

        XCTAssertEqual(token, "pk.old")
        await assertEventually { self.fetcher.calls == 2 }
        XCTAssertEqual(cached, "pk.old")
        XCTAssertEqual(applied, ["pk.old"])
    }

    func testPrefetch_fetchesAgainAfterAFailedRefreshButNotAfterASuccess() async {
        let provider = makeProvider(cached: "pk.old")
        provider.prefetch()
        await answer(0, .failure(MapboxTokenError.network))

        provider.prefetch()
        await answer(1, .success("pk.old"))
        provider.prefetch()

        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(fetcher.calls, 2)
    }

    func testMiss_awaitsTheServerThenStoresAndApplies() async {
        let provider = makeProvider()
        let caller = await call { try await provider.token() }
        await assertEventually { self.fetcher.calls == 1 }
        XCTAssertNil(caller.result)

        await answer(0, .success("pk.server"))

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .success("pk.server"))
        XCTAssertEqual(provider.currentToken, "pk.server")
        XCTAssertEqual(cached, "pk.server")
        XCTAssertEqual(applied, ["pk.server"])
    }

    func testConcurrentCallersAndPrefetch_shareOneRequest() async {
        let provider = makeProvider()
        provider.prefetch()
        let first = await call { try await provider.token() }
        let second = await call { try await provider.token() }
        let third = await call { try await provider.token(replacing: "pk.other") }
        provider.prefetch()

        await answer(0, .success("pk.server"))

        await assertEventually { first.result != nil && second.result != nil && third.result != nil }
        for caller in [first, second, third] {
            XCTAssertEqual(caller.result, .success("pk.server"))
        }
        XCTAssertEqual(fetcher.calls, 1)
        XCTAssertEqual(applied, ["pk.server"])
    }

    // MARK: Cancellation

    func testCancellingOneCaller_endsOnlyItsWait() async {
        let provider = makeProvider()
        let cancelled = await call { try await provider.token() }
        let other = await call { try await provider.token() }

        cancelled.task?.cancel()

        await assertEventually { cancelled.result != nil }
        XCTAssertEqual(cancelled.result, .failure(.cancelled))
        XCTAssertNil(other.result)
        await answer(0, .success("pk.server"))
        await assertEventually { other.result != nil }
        XCTAssertEqual(other.result, .success("pk.server"))
        XCTAssertEqual(fetcher.calls, 1)
    }

    func testCancellingTheOnlyCaller_stillStoresTheReply() async {
        let provider = makeProvider()
        let caller = await call { try await provider.token() }
        caller.task?.cancel()
        await assertEventually { caller.result != nil }

        await answer(0, .success("pk.server"))

        await assertEventually { provider.currentToken == "pk.server" }
        XCTAssertEqual(cached, "pk.server")
    }

    func testAlreadyCancelledCaller_isCancelledAndStartsNoRequest() async {
        let provider = makeProvider()
        let task = Task { try await provider.token() }
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? MapboxTokenError, .cancelled)
        }
        XCTAssertEqual(fetcher.calls, 0)
    }

    // MARK: Timeout and failure

    func testTimeout_failsWithNetworkAndALateReplyIsIgnored() async {
        let provider = makeProvider(timeout: .milliseconds(50))
        let caller = await call { try await provider.token() }

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .failure(.network))

        await answer(0, .success("pk.late"))

        XCTAssertNil(provider.currentToken)
        XCTAssertNil(cached)
        XCTAssertEqual(applied, [])
    }

    func testLateReplyOfATimedOutRequest_doesNotFinishTheNextOne() async {
        let provider = makeProvider(timeout: .milliseconds(500))
        let first = await call { try await provider.token() }
        await assertEventually { first.result != nil }
        let second = await call { try await provider.token() }
        await assertEventually { self.fetcher.calls == 2 }

        fetcher.answer(0, with: .success("pk.late"))
        fetcher.answer(1, with: .success("pk.second"))

        await assertEventually { second.result != nil }
        XCTAssertEqual(second.result, .success("pk.second"))
        XCTAssertEqual(applied, ["pk.second"])
    }

    func testFailure_isNotRememberedAndARetrySucceeds() async {
        for (thrown, expected) in [
            (MapboxTokenError.network as any Error, MapboxTokenError.network),
            (MapboxTokenError.notConfigured, .notConfigured),
            (URLError(.badServerResponse), .network)
        ] {
            fetcher = FakeTokenFetcher()
            let provider = makeProvider()
            let failed = await call { try await provider.token() }
            await answer(0, .failure(thrown))
            await assertEventually { failed.result != nil }
            XCTAssertEqual(failed.result, .failure(expected))
            XCTAssertNil(cached)

            let retried = await call { try await provider.token() }
            await answer(1, .success("pk.retry"))
            await assertEventually { retried.result != nil }
            XCTAssertEqual(retried.result, .success("pk.retry"))
            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    // MARK: Validation

    func testServerValueThatIsNotPublic_isRejected() async {
        for value in ["", "   \n", "sk.secret-value", "  sk.padded ", "PK.upper", "$(MAPBOX_ACCESS_TOKEN)"] {
            fetcher = FakeTokenFetcher()
            let provider = makeProvider()
            let caller = await call { try await provider.token() }

            await answer(0, .success(value))

            await assertEventually { caller.result != nil }
            XCTAssertEqual(caller.result, .failure(.notConfigured), "'\(value)'")
            XCTAssertNil(provider.currentToken)
            XCTAssertNil(cached)
        }
        XCTAssertEqual(applied, [])
    }

    func testUnusableServerValue_keepsTheCachedToken() async {
        let provider = makeProvider(cached: "pk.old")

        provider.prefetch()
        await answer(0, .success("sk.secret-value"))

        XCTAssertEqual(provider.currentToken, "pk.old")
        XCTAssertEqual(cached, "pk.old")
        XCTAssertEqual(applied, ["pk.old"])
    }

    func testPaddedServerValue_isTrimmed() async {
        let provider = makeProvider()
        let caller = await call { try await provider.token() }

        await answer(0, .success("  pk.padded \n"))

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .success("pk.padded"))
        XCTAssertEqual(cached, "pk.padded")
        XCTAssertEqual(applied, ["pk.padded"])
    }

    func testUnusableCachedValue_isIgnored() {
        for value in ["", "   ", "sk.secret-value", "not-a-token"] {
            let provider = makeProvider(cached: value)

            XCTAssertNil(provider.currentToken, "'\(value)'")
        }
        XCTAssertEqual(applied, [])
    }

    func testPaddedCachedValue_isTrimmed() {
        let provider = makeProvider(cached: " pk.padded\n")

        XCTAssertEqual(provider.currentToken, "pk.padded")
        XCTAssertEqual(applied, ["pk.padded"])
    }

    // MARK: token(replacing:)

    func testReplacing_anAlreadyReplacedToken_returnsTheCurrentOneWithoutFetching() async throws {
        let provider = makeProvider(cached: "pk.current")

        let token = try await provider.token(replacing: "pk.older")

        XCTAssertEqual(token, "pk.current")
        XCTAssertEqual(fetcher.calls, 0)
    }

    func testReplacing_theCurrentToken_returnsTheNewOneEvenAfterARefresh() async {
        let provider = makeProvider(cached: "pk.old")
        provider.prefetch()
        await answer(0, .success("pk.old"))

        let caller = await call { try await provider.token(replacing: "pk.old") }
        await answer(1, .success("pk.new"))

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .success("pk.new"))
        XCTAssertEqual(applied, ["pk.old", "pk.new"])
        XCTAssertEqual(cached, "pk.new")
    }

    func testReplacing_whenTheServerHasNoOtherToken_returnsTheSameOne() async {
        let provider = makeProvider(cached: "pk.old")

        let caller = await call { try await provider.token(replacing: "pk.old") }
        await answer(0, .success("pk.old"))

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .success("pk.old"))
        XCTAssertEqual(applied, ["pk.old"])
    }

    func testReplacing_whenTheFetchFails_throwsAndKeepsTheToken() async {
        let provider = makeProvider(cached: "pk.old")

        let caller = await call { try await provider.token(replacing: "pk.old") }
        await answer(0, .failure(MapboxTokenError.network))

        await assertEventually { caller.result != nil }
        XCTAssertEqual(caller.result, .failure(.network))
        XCTAssertEqual(provider.currentToken, "pk.old")
        XCTAssertEqual(cached, "pk.old")
    }

    // MARK: Inert

    func testInertFetcher_offersOnlyTheCachedToken() async throws {
        defaults.set("pk.cached", forKey: CachingMapboxTokenProvider.cacheKey)
        let provider = CachingMapboxTokenProvider(
            fetcher: InertMapboxTokenFetcher(), defaults: defaults, apply: { _ in }
        )

        let token = try await provider.token()

        XCTAssertEqual(token, "pk.cached")
    }

    func testInertProvider_hasNoTokenAndAlwaysFails() async {
        let provider = InertMapboxTokenProvider()
        XCTAssertNil(provider.currentToken)
        for replacing in [false, true] {
            do {
                _ = replacing ? try await provider.token(replacing: "pk.a") : try await provider.token()
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? MapboxTokenError, .notConfigured)
            }
        }
    }
}
