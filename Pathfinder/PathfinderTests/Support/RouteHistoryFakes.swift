import XCTest
@testable import Pathfinder

/// In-memory history. Saves and usage reads can be held and released by the test.
@MainActor
final class FakeRouteHistoryStore: RouteHistoryStoring {
    struct Save: Equatable {
        let route: TravelRoute
        let id: UUID
        let destination: GeoPoint
        let userID: String
        let limit: Int?
    }

    var enabledUsers: Set<String> = []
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
    private(set) var deletedUserIDs: [String] = []
    private var pendingSaves: [CheckedContinuation<Void, Never>] = []
    private var pendingUsage: [Int: CheckedContinuation<Result<RouteHistoryUsage, any Error>, Never>] = [:]

    func isSavingEnabled(for userID: String) -> Bool { enabledUsers.contains(userID) }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
        preferenceWrites.append(userID)
        if isEnabled {
            enabledUsers.insert(userID)
        } else {
            enabledUsers.remove(userID)
        }
    }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String,
        limit: Int?
    ) async throws {
        saves.append(Save(route: route, id: id, destination: destination, userID: userID, limit: limit))
        if holdsSaves {
            await withCheckedContinuation { pendingSaves.append($0) }
        }
        finishedSaves += 1
        if let saveError { throw saveError }
    }

    func releaseSave() {
        guard !pendingSaves.isEmpty else { return }
        pendingSaves.removeFirst().resume()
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
        if let deletionError { throw deletionError }
        enabledUsers.remove(userID)
        usageByUser[userID] = nil
    }
}
