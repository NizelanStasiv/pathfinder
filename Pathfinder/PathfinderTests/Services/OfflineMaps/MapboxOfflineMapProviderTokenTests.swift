import XCTest
@testable import Pathfinder

/// The provider with a token source. Loads start only once it has a token.
@MainActor
final class MapboxOfflineMapProviderTokenTests: XCTestCase {

    private var store: FakeOfflineStore!
    private var tokens: GatedMapboxTokens!
    private var provider: MapboxOfflineMapProvider!

    override func setUp() async throws {
        store = FakeOfflineStore()
        tokens = GatedMapboxTokens()
        provider = MapboxOfflineMapProvider(store: store, tokens: tokens)
    }

    override func tearDown() async throws {
        tokens.answer(.failure(MapboxTokenError.network))
    }

    private final class Consumer {
        var values: [Double] = []
        var error: OfflineMapError?
        var isDone = false
        var task: Task<Void, Never>?

        init(_ stream: AsyncThrowingStream<Double, any Error>) {
            task = Task {
                do {
                    for try await value in stream { values.append(value) }
                } catch {
                    self.error = error as? OfflineMapError
                }
                isDone = true
            }
        }
    }

    private func start() -> Consumer {
        Consumer(provider.download(name: "City", bounds: .box()))
    }

    private func assertEventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func assertNoLoads(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(store.stylePacks.isEmpty, file: file, line: line)
        XCTAssertTrue(store.regionLoads.isEmpty, file: file, line: line)
    }

    func testDownload_waitsForTheTokenBeforeStartingLoads() async {
        let consumer = start()
        await assertEventually { self.tokens.pendingCount == 1 && consumer.values == [0] }
        assertNoLoads()

        tokens.answer(.success("pk.a"))

        await assertEventually { self.store.regionLoads.count == 1 }
        XCTAssertEqual(store.stylePacks.count, 1)
        store.stylePacks[0].completion(nil)
        store.regionLoads[0].completion(nil)
        await assertEventually { consumer.isDone }
        XCTAssertNil(consumer.error)
        XCTAssertEqual(consumer.values.last, 1)
    }

    func testDownload_withAKnownToken_startsLoadsAtOnceWithoutAsking() {
        tokens.currentToken = "pk.a"

        _ = start()

        XCTAssertEqual(store.stylePacks.count, 1)
        XCTAssertEqual(store.regionLoads.count, 1)
        XCTAssertEqual(tokens.calls, 0)
        XCTAssertEqual(tokens.prefetches, 1)
    }

    func testDownload_tokenFailure_endsTheStreamAndStartsNoLoad() async {
        for (tokenError, expected) in [
            (MapboxTokenError.network, OfflineMapError.network),
            (.notConfigured, .unknown),
            (.cancelled, .unknown)
        ] {
            let consumer = start()
            await assertEventually { self.tokens.pendingCount == 1 }

            tokens.answer(.failure(tokenError))

            await assertEventually { consumer.isDone }
            XCTAssertEqual(consumer.error, expected, "\(tokenError)")
            assertNoLoads()
        }
    }

    func testCancelWhileWaiting_startsNoLoadWhenTheTokenArrivesAndAllowsANewDownload() async {
        let consumer = start()
        await assertEventually { self.tokens.pendingCount == 1 && consumer.values == [0] }

        consumer.task?.cancel()
        await assertEventually { consumer.isDone && !self.store.removedRegions.isEmpty }
        tokens.answer(.success("pk.a"))

        // The next download starts its loads, and only its own.
        let next = start()
        await assertEventually { self.store.regionLoads.count == 1 }
        XCTAssertEqual(store.stylePacks.count, 1)
        XCTAssertNil(consumer.error)
        XCTAssertNil(next.error)
    }

    func testRemoveOfAStoredRegionWhileWaiting_leavesTheDownloadRunning() async throws {
        store.storedRegions = [.stub("old")]
        let consumer = start()
        await assertEventually { self.tokens.pendingCount == 1 }

        try await provider.remove("old")
        let second = start()
        await assertEventually { second.isDone }
        XCTAssertEqual(second.error, .downloadInProgress)

        XCTAssertFalse(consumer.isDone)
        XCTAssertEqual(store.stylePackRemovals, 0)
        tokens.answer(.success("pk.a"))
        await assertEventually { self.store.regionLoads.count == 1 }
    }

    func testListingAndRemoval_needNoToken() async throws {
        store.storedRegions = [.stub("a")]

        let regions = try await provider.regions()
        try await provider.remove("a")

        XCTAssertEqual(regions.map(\.id), ["a"])
        XCTAssertEqual(store.removedRegions, ["a"])
        XCTAssertEqual(tokens.calls, 0)
    }

    func testRejectedBounds_askForNoToken() async {
        let consumer = Consumer(provider.download(name: "City", bounds: .box(south: 51)))

        await assertEventually { consumer.isDone }

        XCTAssertEqual(consumer.error, .invalidBounds)
        XCTAssertEqual(tokens.calls, 0)
    }
}
