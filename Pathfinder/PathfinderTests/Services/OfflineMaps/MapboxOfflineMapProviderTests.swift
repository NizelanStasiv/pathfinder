import XCTest
@testable import Pathfinder

@MainActor
final class MapboxOfflineMapProviderTests: XCTestCase {

    private var store: FakeOfflineStore!
    private var provider: MapboxOfflineMapProvider!

    override func setUp() async throws {
        store = FakeOfflineStore()
        provider = MapboxOfflineMapProvider(store: store)
    }

    /// Consumes a stream in the background and records what it delivers.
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

    private func start(_ bounds: OfflineMapBounds = .box()) -> Consumer {
        Consumer(provider.download(name: "City", bounds: bounds))
    }

    private func assertEventually(
        _ condition: () -> Bool,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, message, file: file, line: line)
    }

    func testDownload_success_yieldsZeroThenOneAfterBothParts() async {
        let consumer = start()
        XCTAssertEqual(store.regionNames, ["City"])
        store.stylePacks[0].progress(1, 2)
        store.regionLoads[0].progress(1, 2)
        store.regionLoads[0].completion(nil)
        await assertEventually { consumer.values.count == 3 }
        XCTAssertFalse(consumer.isDone)

        store.stylePacks[0].completion(nil)

        await assertEventually { consumer.isDone }
        XCTAssertEqual(consumer.values.first, 0)
        XCTAssertEqual(consumer.values.last, 1)
        XCTAssertEqual(consumer.values, consumer.values.sorted())
        XCTAssertNil(consumer.error)
        XCTAssertTrue(store.removedRegions.isEmpty)
    }

    func testDownload_rejectedBounds_neverTouchStore() async {
        for (bounds, expected) in [
            (OfflineMapBounds.box(south: 51), OfflineMapError.invalidBounds),
            (.box(south: 0, west: 0, north: 1, east: 1), .regionTooLarge)
        ] {
            let consumer = start(bounds)

            await assertEventually { consumer.isDone }

            XCTAssertEqual(consumer.error, expected)
            XCTAssertEqual(consumer.values, [])
        }
        XCTAssertTrue(store.stylePacks.isEmpty)
        XCTAssertTrue(store.regionLoads.isEmpty)
    }

    func testDownload_onePartFails_cancelsOtherAndRemovesRegionAndStylePack() async {
        for failsStylePack in [true, false] {
            store = FakeOfflineStore()
            provider = MapboxOfflineMapProvider(store: store)
            let consumer = start()
            let failing = failsStylePack ? store.stylePacks[0] : store.regionLoads[0]
            let other = failsStylePack ? store.regionLoads[0] : store.stylePacks[0]

            failing.completion(.network)

            await assertEventually { consumer.isDone && self.store.stylePackRemovals == 1 }
            XCTAssertEqual(consumer.error, .network)
            XCTAssertEqual(other.cancellations.count, 1)
            XCTAssertEqual(store.removedRegions, store.regionIDs)
        }
    }

    func testDownload_failureWithOtherRegions_keepsStylePack() async {
        store.storedRegions = [.stub("old")]
        let consumer = start()

        store.regionLoads[0].completion(.storage)

        await assertEventually { consumer.isDone && self.store.regionsCalls == 1 }
        XCTAssertEqual(consumer.error, .storage)
        XCTAssertEqual(store.stylePackRemovals, 0)
    }

    func testDownload_partialRegionRemovalFails_keepsStylePack() async {
        store.removeRegionError = OfflineMapError.unknown
        let consumer = start()

        store.regionLoads[0].completion(.network)

        await assertEventually { consumer.isDone && !self.store.removedRegions.isEmpty }
        XCTAssertEqual(store.regionsCalls, 0)
        XCTAssertEqual(store.stylePackRemovals, 0)
    }

    func testCancellingConsumer_cancelsLoadsRemovesRegionAndAllowsNewDownload() async {
        let consumer = start()
        await assertEventually { consumer.values == [0] }

        consumer.task?.cancel()

        await assertEventually { consumer.isDone && self.store.stylePackRemovals == 1 }
        XCTAssertNil(consumer.error)
        XCTAssertEqual(store.stylePacks[0].cancellations.count, 1)
        XCTAssertEqual(store.regionLoads[0].cancellations.count, 1)
        XCTAssertEqual(store.removedRegions, [store.regionIDs[0]])

        let next = start()
        await assertEventually { next.values == [0] }
        XCTAssertEqual(store.regionLoads.count, 2)
        XCTAssertNotEqual(store.regionIDs[0], store.regionIDs[1])
        XCTAssertNil(next.error)
    }

    func testNewDownloadRightAfterCancel_keepsSharedStylePack() async {
        let consumer = start()
        await assertEventually { consumer.values == [0] }
        consumer.task?.cancel()
        await assertEventually { self.store.regionLoads[0].cancellations.count == 1 }

        // Starts before or while the cancelled region is being discarded.
        let next = start()

        await assertEventually { self.store.regionsCalls == 1 }
        XCTAssertEqual(store.stylePackRemovals, 0)
        XCTAssertFalse(next.isDone)
    }

    func testSecondDownload_isRejectedAndFirstContinues() async {
        let first = start()
        let second = start()

        await assertEventually { second.isDone }

        XCTAssertEqual(second.error, .downloadInProgress)
        XCTAssertEqual(store.regionLoads.count, 1)
        XCTAssertEqual(store.regionLoads[0].cancellations.count, 0)
        store.stylePacks[0].completion(nil)
        store.regionLoads[0].completion(nil)
        await assertEventually { first.isDone }
        XCTAssertNil(first.error)

        _ = start()
        XCTAssertEqual(store.regionLoads.count, 2, "A finished download does not block the next one")
    }

    func testRegions_hidesActiveDownloadOnly() async throws {
        _ = start()
        store.storedRegions = [.stub("old"), .stub(store.regionIDs[0])]

        let during = try await provider.regions()
        XCTAssertEqual(during.map(\.id), ["old"])

        store.stylePacks[0].completion(nil)
        store.regionLoads[0].completion(nil)
        let after = try await provider.regions()
        XCTAssertEqual(after.count, 2)
    }

    func testRemove_stylePackGoesOnlyWithLastRegion() async throws {
        store.storedRegions = [.stub("a"), .stub("b")]

        try await provider.remove("a")
        XCTAssertEqual(store.stylePackRemovals, 0)

        try await provider.remove("b")
        XCTAssertEqual(store.stylePackRemovals, 1)
        XCTAssertEqual(store.removedRegions, ["a", "b"])
    }

    func testRemoveLastStoredRegion_duringDownload_keepsStylePack() async throws {
        store.storedRegions = [.stub("old")]
        let consumer = start()

        try await provider.remove("old")

        XCTAssertEqual(store.stylePackRemovals, 0)
        XCTAssertFalse(consumer.isDone)
        XCTAssertEqual(store.regionLoads[0].cancellations.count, 0)
    }

    func testRemove_activeDownload_cancelsIt() async throws {
        let consumer = start()

        try await provider.remove(store.regionIDs[0])

        await assertEventually { consumer.isDone && self.store.removedRegions.count == 2 }
        XCTAssertEqual(consumer.error, .cancelled)
        XCTAssertEqual(store.regionLoads[0].cancellations.count, 1)
        XCTAssertEqual(store.stylePacks[0].cancellations.count, 1)
    }

    func testRemoveAndRegions_mapErrors() async {
        store.removeRegionError = URLError(.timedOut)
        store.regionsError = NSError(domain: "x", code: 1)

        do {
            try await provider.remove("a")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? OfflineMapError, .network)
        }
        XCTAssertEqual(store.stylePackRemovals, 0)
        do {
            _ = try await provider.regions()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? OfflineMapError, .unknown)
        }
    }

    func testRemove_stylePackFailure_doesNotFailRemoval() async throws {
        store.storedRegions = [.stub("a")]
        store.removeStylePackError = OfflineMapError.storage

        try await provider.remove("a")

        XCTAssertEqual(store.stylePackRemovals, 1)
    }
}
