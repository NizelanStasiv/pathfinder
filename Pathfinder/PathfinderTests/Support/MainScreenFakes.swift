import Synchronization
import XCTest
@testable import Pathfinder

/// Polls on the main actor until the condition holds. Returns `false` on timeout.
@MainActor
func eventually(timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !condition() {
        if Date() > deadline { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

/// Counts calls made from any thread.
nonisolated final class CallCounter: Sendable {
    private let value = Mutex(0)
    var count: Int { value.withLock { $0 } }
    func increment() { value.withLock { $0 += 1 } }
}

extension GeoPoint {
    static let home = GeoPoint(latitude: 50.45, longitude: 30.523)
    static let work = GeoPoint(latitude: 49.84, longitude: 24.03)
}

extension OfflineMapBounds {
    static func box(south: Double = 50, west: Double = 30, north: Double = 50.1, east: Double = 30.1) -> OfflineMapBounds {
        OfflineMapBounds(
            southWest: GeoPoint(latitude: south, longitude: west),
            northEast: GeoPoint(latitude: north, longitude: east)
        )
    }
}

/// Suspends every request until the test answers it, in any order.
@MainActor
final class FakeRouteProvider: RouteProviding {
    struct Call: Equatable {
        let origin: GeoPoint
        let destination: GeoPoint
        let mode: TravelMode
    }

    private(set) var calls: [Call] = []
    /// Indices of requests whose answer has been handed back to the caller.
    private(set) var returned: Set<Int> = []
    private(set) var cancelled: Set<Int> = []
    private var pending: [Int: CheckedContinuation<Result<TravelRoute, any Error>, Never>] = [:]

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        let index = calls.count
        calls.append(Call(origin: origin, destination: destination, mode: mode))
        let result = await withCheckedContinuation { pending[index] = $0 }
        if Task.isCancelled { cancelled.insert(index) }
        returned.insert(index)
        return try result.get()
    }

    func answer(_ index: Int, with result: Result<TravelRoute, any Error>) {
        pending.removeValue(forKey: index)?.resume(returning: result)
    }

    func isPending(_ index: Int) -> Bool { pending[index] != nil }
}

@MainActor
final class FakeLocationProvider: LocationProviding {
    private(set) var authorizationRequests = 0
    private var continuation: AsyncStream<LocationSnapshot>.Continuation?
    var isObserved: Bool { continuation != nil }

    func updates() -> AsyncStream<LocationSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSnapshot.self)
        self.continuation = continuation
        return stream
    }

    func requestAuthorization() { authorizationRequests += 1 }

    func send(_ snapshot: LocationSnapshot) { continuation?.yield(snapshot) }
}

@MainActor
final class FakeDownloadKeepAlive: DownloadKeepingAlive {
    private(set) var begins = 0
    private(set) var ends = 0
    func begin() { begins += 1 }
    func end() { ends += 1 }
}

@MainActor
final class FakeTransitOpener: TransitDirectionsOpening {
    private(set) var destinations: [GeoPoint] = []
    func openTransitDirections(to destination: GeoPoint) { destinations.append(destination) }
}

@MainActor
final class FakeOfflineMapProvider: OfflineMapProviding {
    final class Download {
        let name: String
        let bounds: OfflineMapBounds
        let continuation: AsyncThrowingStream<Double, any Error>.Continuation
        let cancellations = CallCounter()

        init(name: String, bounds: OfflineMapBounds, continuation: AsyncThrowingStream<Double, any Error>.Continuation) {
            self.name = name
            self.bounds = bounds
            self.continuation = continuation
        }
    }

    var storedRegions: [OfflineMapRegion] = []
    var regionsError: (any Error)?
    var removeError: (any Error)?
    /// When set, `regions()` waits for `answerRegions`.
    var holdsRegions = false
    private(set) var regionRequests = 0
    private(set) var regionsReturned: Set<Int> = []
    private(set) var downloads: [Download] = []
    private(set) var removed: [String] = []
    private var pendingRegions: [Int: CheckedContinuation<[OfflineMapRegion], Never>] = [:]

    func regions() async throws -> [OfflineMapRegion] {
        let index = regionRequests
        regionRequests += 1
        if holdsRegions {
            let answer = await withCheckedContinuation { pendingRegions[index] = $0 }
            regionsReturned.insert(index)
            return answer
        }
        if let regionsError { throw regionsError }
        return storedRegions
    }

    func answerRegions(_ index: Int, with regions: [OfflineMapRegion]) {
        pendingRegions.removeValue(forKey: index)?.resume(returning: regions)
    }

    func download(name: String, bounds: OfflineMapBounds) -> AsyncThrowingStream<Double, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Double.self, throwing: (any Error).self)
        let download = Download(name: name, bounds: bounds, continuation: continuation)
        let cancellations = download.cancellations
        continuation.onTermination = { termination in
            if case .cancelled = termination { cancellations.increment() }
        }
        downloads.append(download)
        return stream
    }

    func remove(_ regionID: OfflineMapRegion.ID) async throws {
        removed.append(regionID)
        if let removeError { throw removeError }
        storedRegions.removeAll { $0.id == regionID }
    }
}

extension OfflineMapRegion {
    static func stub(_ id: String, bounds: OfflineMapBounds? = .box()) -> OfflineMapRegion {
        OfflineMapRegion(id: id, name: id, sizeInBytes: 10, isComplete: true, bounds: bounds)
    }
}

/// Records SDK calls. The test drives the load callbacks by hand.
@MainActor
final class FakeOfflineStore: OfflineMapStoring {
    struct Load {
        let progress: LoadProgress
        let completion: LoadCompletion
        let cancellations: CallCounter
    }

    var storedRegions: [OfflineMapRegion] = []
    var regionsError: (any Error)?
    var removeRegionError: (any Error)?
    var removeStylePackError: (any Error)?
    private(set) var stylePacks: [Load] = []
    private(set) var regionLoads: [Load] = []
    private(set) var regionIDs: [String] = []
    private(set) var regionNames: [String] = []
    private(set) var removedRegions: [String] = []
    private(set) var regionsCalls = 0
    private(set) var stylePackRemovals = 0

    func regions() async throws -> [OfflineMapRegion] {
        regionsCalls += 1
        if let regionsError { throw regionsError }
        return storedRegions
    }

    func loadStylePack(progress: @escaping LoadProgress, completion: @escaping LoadCompletion) -> OfflineLoad {
        let cancellations = CallCounter()
        stylePacks.append(Load(progress: progress, completion: completion, cancellations: cancellations))
        return OfflineLoad { cancellations.increment() }
    }

    func loadRegion(
        id: String,
        name: String,
        bounds: OfflineMapBounds,
        progress: @escaping LoadProgress,
        completion: @escaping LoadCompletion
    ) -> OfflineLoad {
        let cancellations = CallCounter()
        regionIDs.append(id)
        regionNames.append(name)
        regionLoads.append(Load(progress: progress, completion: completion, cancellations: cancellations))
        return OfflineLoad { cancellations.increment() }
    }

    func removeRegion(id: String) async throws {
        removedRegions.append(id)
        if let removeRegionError { throw removeRegionError }
        storedRegions.removeAll { $0.id == id }
    }

    func removeStylePack() async throws {
        stylePackRemovals += 1
        if let removeStylePackError { throw removeStylePackError }
    }
}
