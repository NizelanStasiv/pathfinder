//
//  InertMapboxTokenFetcher.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

/// Never reaches the server, so that a provider offers only its cached token.
struct InertMapboxTokenFetcher: MapboxTokenFetching {
    func fetchToken() async throws -> String {
        throw MapboxTokenError.notConfigured
    }
}
