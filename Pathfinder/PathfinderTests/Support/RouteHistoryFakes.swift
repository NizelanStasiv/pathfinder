import XCTest
@testable import Pathfinder

/// In-memory history. The test holds and releases saves, usage reads and the
/// removal of all paths, and drives the entry streams by hand.
@MainActor
final class FakeRouteHistoryStore: RouteHistoryStoring {
    struct Save: Equatable {
        let route: TravelRoute
        let id: UUID
        let destination: GeoPoint
        let userID: String
    }

    struct Deletion: Equatable {
        let id: UUID
        let userID: String
    }

    struct Trim: Equatable {
        let limit: Int
        let id: UUID
        let userID: String
    }

    struct Listener {
        let userID: String
        let limit: Int
        let continuation: AsyncThrowingStream<RouteHistoryPage, any Error>.Continuation
    }

    var enabledUsers: Set<String> = []
    var declinedUsers: Set<String> = []
    /// Saves answer `.skipped` unless saving is on when they finish, as the real store does.
    var honorsPreference = false
    var skipsSaves = false
    /// Queued writes wait for `answerConfirmation`.
    var holdsConfirmations = false
    private var activations: [String: Int] = [:]
    /// Indices into `saves` of the writes whose confirmation is waiting.
    private var pendingConfirmations: [Int: CheckedContinuation<(any Error)?, Never>] = [:]
    private(set) var answeredConfirmations: Set<Int> = []
    var usageByUser: [String: RouteHistoryUsage] = [:]
    var saveError: (any Error)?
    var usageError: (any Error)?
    var deletionError: (any Error)?
    var holdsSaves = false
    var holdsUsage = false

    /// Calls that reached the store, in order.
    private(set) var saves: [Save] = []
    private(set) var finishedSaves = 0
    private(set) var preferenceWrites: [String] = []
    private(set) var usageRequests: [String] = []
    private(set) var usageReturned: Set<Int> = []
    /// Users whose paths were all removed.
    private(set) var deletedUserIDs: [String] = []
    private(set) var clearedUserIDs: [String] = []
    private(set) var deletions: [Deletion] = []
    private(set) var trims: [Trim] = []
    var trimError: (any Error)?
    /// When its `onReached` is set, `trim` waits for `open()`.
    let trimGate = Gate()
    private(set) var listeners: [Listener] = []
    private(set) var terminatedListeners: Set<Int> = []
    let deleteAllGate = Gate()
    private var pendingSaves: [CheckedContinuation<Void, Never>] = []
    private var pendingUsage: [Int: CheckedContinuation<Result<RouteHistoryUsage, any Error>, Never>] = [:]

    func isSavingEnabled(for userID: String) -> Bool { enabledUsers.contains(userID) }

    func hasChosenSaving(for userID: String) -> Bool {
        enabledUsers.contains(userID) || declinedUsers.contains(userID)
    }

    func savingActivations(for userID: String) -> Int { activations[userID, default: 0] }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
        preferenceWrites.append(userID)
        if isEnabled {
            if !enabledUsers.contains(userID) { activations[userID, default: 0] += 1 }
            enabledUsers.insert(userID)
            declinedUsers.remove(userID)
        } else {
            enabledUsers.remove(userID)
            declinedUsers.insert(userID)
        }
    }

    func clearPreference(for userID: String) {
        clearedUserIDs.append(userID)
        enabledUsers.remove(userID)
        declinedUsers.remove(userID)
    }

    func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error> {
        let (stream, continuation) = AsyncThrowingStream<RouteHistoryPage, any Error>.makeStream()
        let index = listeners.count
        listeners.append(Listener(userID: userID, limit: limit, continuation: continuation))
        continuation.onTermination = { _ in
            Task { @MainActor in self.terminatedListeners.insert(index) }
        }
        return stream
    }

    func send(_ entries: [RouteHistoryEntry], hasMore: Bool = false, to index: Int) {
        listeners[index].continuation.yield(RouteHistoryPage(entries: entries, hasMore: hasMore))
    }

    func failStream(_ index: Int, with error: any Error = RouteHistoryError.failed) {
        listeners[index].continuation.finish(throwing: error)
    }

    /// The stream removes the row, so the test sends the next page itself.
    func delete(id: UUID, for userID: String) async throws {
        deletions.append(Deletion(id: id, userID: userID))
        if let deletionError { throw deletionError }
    }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String
    ) async throws -> RouteHistoryWrite {
        let index = saves.count
        saves.append(Save(route: route, id: id, destination: destination, userID: userID))
        if holdsSaves {
            await withCheckedContinuation { pendingSaves.append($0) }
        }
        finishedSaves += 1
        if let saveError { throw saveError }
        if skipsSaves || (honorsPreference && !enabledUsers.contains(userID)) { return .skipped }
        guard holdsConfirmations else { return .queued() }
        return .queued {
            let error = await withCheckedContinuation { self.pendingConfirmations[index] = $0 }
            self.answeredConfirmations.insert(index)
            if let error { throw error }
        }
    }

    func isConfirmationPending(_ index: Int) -> Bool { pendingConfirmations[index] != nil }

    /// `nil` accepts the write of `saves[index]`.
    func answerConfirmation(_ index: Int, with error: (any Error)? = nil) {
        pendingConfirmations.removeValue(forKey: index)?.resume(returning: error)
    }

    func releaseSave() {
        guard !pendingSaves.isEmpty else { return }
        pendingSaves.removeFirst().resume()
    }

    /// Only records the call.
    func trim(to limit: Int, keeping id: UUID, for userID: String) async throws {
        trims.append(Trim(limit: limit, id: id, userID: userID))
        await trimGate.pass()
        if let trimError { throw trimError }
    }

    func usage(for userID: String) async throws -> RouteHistoryUsage {
        let index = usageRequests.count
        usageRequests.append(userID)
        if holdsUsage {
            let result = await withCheckedContinuation { pendingUsage[index] = $0 }
            usageReturned.insert(index)
            return try result.get()
        }
        if let usageError { throw usageError }
        return usageByUser[userID] ?? RouteHistoryUsage()
    }

    func isUsagePending(_ index: Int) -> Bool { pendingUsage[index] != nil }

    func answerUsage(_ index: Int, with result: Result<RouteHistoryUsage, any Error>) {
        pendingUsage.removeValue(forKey: index)?.resume(returning: result)
    }

    func deleteAll(for userID: String) async throws {
        deletedUserIDs.append(userID)
        await deleteAllGate.pass()
        if let deletionError { throw deletionError }
        usageByUser[userID] = nil
    }
}

extension RouteHistoryEntry {
    static func stub(
        _ index: Int = 0,
        mode: TravelMode = .walking,
        savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> RouteHistoryEntry {
        RouteHistoryEntry(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!,
            savedAt: savedAt,
            destination: .work,
            route: TravelRoute(mode: mode, geometry: [.home, .work], duration: 600, distance: 900)
        )
    }

    static func stubs(_ count: Int) -> [RouteHistoryEntry] {
        (0..<count).map { stub($0) }
    }
}
