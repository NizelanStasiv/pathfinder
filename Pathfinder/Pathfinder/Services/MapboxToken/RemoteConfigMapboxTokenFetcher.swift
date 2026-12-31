//
//  RemoteConfigMapboxTokenFetcher.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import FirebaseRemoteConfig
import Foundation
import os

/// The token from the `mapbox_access_token` parameter of Firebase Remote
/// Config. Never log the value.
struct RemoteConfigMapboxTokenFetcher: MapboxTokenFetching {
    private static let key = "mapbox_access_token"
    private static let timeout: TimeInterval = 10

    private let remoteConfig: RemoteConfig
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "MapboxToken")

    /// The timeout applies to every fetch of this instance, which is shared.
    init(remoteConfig: RemoteConfig = RemoteConfig.remoteConfig()) {
        let settings = RemoteConfigSettings()
        settings.fetchTimeout = Self.timeout
        remoteConfig.configSettings = settings
        self.remoteConfig = remoteConfig
    }

    func fetchToken() async throws -> String {
        do {
            // 0 for this request only: a cached value could be the rotated or
            // rejected token, and the provider already limits how often it asks.
            let previousFetch = remoteConfig.lastFetchTime
            let status = try await remoteConfig.fetch(withExpirationDuration: 0)
            // The SDK can report a failure without an error, or the previous
            // success while another fetch runs: only a real one moves the time.
            guard status == .success, remoteConfig.lastFetchTime != previousFetch else {
                throw MapboxTokenError.network
            }
            try Task.checkCancellation()
            _ = try await remoteConfig.activate()
            try Task.checkCancellation()
        } catch {
            let code = error as NSError
            logger.error("Fetch failed: \(code.domain, privacy: .public) \(code.code, privacy: .public)")
            throw Self.map(error)
        }
        let value = remoteConfig.configValue(forKey: Self.key)
        return try Self.token(value.stringValue, from: value.source)
    }

    /// Only a value from the server counts, not an in-app default.
    static func token(_ value: String, from source: RemoteConfigSource) throws -> String {
        guard source == .remote, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MapboxTokenError.notConfigured
        }
        return value
    }

    /// Remote Config does not tell transport errors from other failed
    /// requests, so everything except cancellation may pass on a retry.
    static func map(_ error: any Error) -> MapboxTokenError {
        if let error = error as? MapboxTokenError { return error }
        if error is CancellationError { return .cancelled }

        let error = error as NSError
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return .cancelled }
        return .network
    }
}
