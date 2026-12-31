//
//  MapboxTokenFetching.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

/// Loads the token from the server, without caching.
protocol MapboxTokenFetching {
    /// Every thrown error is a `MapboxTokenError`.
    func fetchToken() async throws -> String
}
