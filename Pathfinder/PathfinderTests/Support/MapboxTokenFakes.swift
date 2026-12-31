import XCTest
@testable import Pathfinder

/// Suspends every fetch until the test answers it, in any order.
@MainActor
final class FakeTokenFetcher: MapboxTokenFetching {
    private(set) var calls = 0
    /// Indices of fetches whose answer has been handed back to the caller.
    private(set) var returned: Set<Int> = []
    private var pending: [Int: CheckedContinuation<Result<String, any Error>, Never>] = [:]

    func fetchToken() async throws -> String {
        let index = calls
        calls += 1
        let result = await withCheckedContinuation { pending[index] = $0 }
        returned.insert(index)
        return try result.get()
    }

    func answer(_ index: Int, with result: Result<String, any Error>) {
        pending.removeValue(forKey: index)?.resume(returning: result)
    }

    func isPending(_ index: Int) -> Bool { pending[index] != nil }
}

/// A token provider whose answers the test gives by hand.
@MainActor
final class GatedMapboxTokens: MapboxTokenProviding {
    var currentToken: String?
    private(set) var calls = 0
    private(set) var prefetches = 0
    private(set) var rejected: [String] = []
    private var pending: [CheckedContinuation<Result<String, any Error>, Never>] = []

    var pendingCount: Int { pending.count }

    init(current: String? = nil) { currentToken = current }

    func prefetch() { prefetches += 1 }

    func token() async throws -> String {
        calls += 1
        if let currentToken { return currentToken }
        return try await wait()
    }

    func token(replacing rejected: String) async throws -> String {
        self.rejected.append(rejected)
        return try await wait()
    }

    /// Answers every waiting caller. A success becomes the current token.
    func answer(_ result: Result<String, any Error>) {
        if case .success(let token) = result { currentToken = token }
        let waiting = pending
        pending = []
        waiting.forEach { $0.resume(returning: result) }
    }

    private func wait() async throws -> String {
        try await withCheckedContinuation { pending.append($0) }.get()
    }
}
