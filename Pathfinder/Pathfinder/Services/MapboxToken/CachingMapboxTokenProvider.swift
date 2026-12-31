//
//  CachingMapboxTokenProvider.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import Foundation
import MapboxMaps

/// Keeps the last good token on the device, so that offline maps and launches
/// without network work. A cached token is used at once and refreshed once per
/// launch. All callers share one request, and failures are not remembered.
/// The token is public, so `UserDefaults` is enough.
final class CachingMapboxTokenProvider: MapboxTokenProviding {
    static let cacheKey = "mapboxAccessToken"

    private let fetcher: any MapboxTokenFetching
    private let defaults: UserDefaults
    private let timeout: Duration
    private let apply: (String) -> Void

    private(set) var currentToken: String?
    /// The server confirmed the token during this launch.
    private var isFresh = false
    private var requestID: UUID?
    private var request: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var waiters: [UUID: CheckedContinuation<String, any Error>] = [:]

    /// `apply` hands the token to the Mapbox SDK and is the only place that does.
    init(
        fetcher: any MapboxTokenFetching,
        defaults: UserDefaults,
        timeout: Duration = .seconds(15),
        apply: @escaping (String) -> Void = { MapboxOptions.accessToken = $0 }
    ) {
        self.fetcher = fetcher
        self.defaults = defaults
        self.timeout = timeout
        self.apply = apply

        if let cached = defaults.string(forKey: Self.cacheKey).flatMap(Self.validated) {
            currentToken = cached
            apply(cached)
        }
    }

    func prefetch() {
        guard !isFresh else { return }
        startRequest()
    }

    func token() async throws -> String {
        guard let currentToken else { return try await requestedToken() }
        prefetch()
        return currentToken
    }

    func token(replacing rejected: String) async throws -> String {
        // Another caller may have replaced it already.
        if let currentToken, currentToken != rejected { return currentToken }
        return try await requestedToken()
    }

    /// Waits for the shared request. Cancellation ends only this caller's wait.
    private func requestedToken() async throws -> String {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: MapboxTokenError.cancelled)
                    return
                }
                waiters[id] = continuation
                startRequest()
            }
        } onCancel: {
            Task { @MainActor in
                self.waiters.removeValue(forKey: id)?.resume(throwing: MapboxTokenError.cancelled)
            }
        }
    }

    private func startRequest() {
        guard requestID == nil else { return }
        let id = UUID()
        requestID = id

        request = Task {
            do {
                let fetched = try await fetcher.fetchToken()
                guard let token = Self.validated(fetched) else { throw MapboxTokenError.notConfigured }
                finish(id, with: .success(token))
            } catch {
                finish(id, with: .failure(error as? MapboxTokenError ?? .network))
            }
        }
        deadline = Task {
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            finish(id, with: .failure(.network))
        }
    }

    /// Runs once per request: a reply after the timeout is ignored.
    private func finish(_ id: UUID, with result: Result<String, MapboxTokenError>) {
        guard id == requestID else { return }
        requestID = nil
        request?.cancel()
        deadline?.cancel()

        if case let .success(token) = result {
            isFresh = true
            if token != currentToken {
                currentToken = token
                defaults.set(token, forKey: Self.cacheKey)
                apply(token)
            }
        }

        let waiting = waiters.values
        waiters = [:]
        for continuation in waiting {
            continuation.resume(with: result.mapError { $0 as any Error })
        }
    }

    /// Only a public token is accepted, also from the cache.
    private nonisolated static func validated(_ token: String) -> String? {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.hasPrefix("pk.") ? token : nil
    }
}
