//
//  InertMapboxTokenProvider.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

/// Stands in where Firebase must not be reached: unit test host and previews.
final class InertMapboxTokenProvider: MapboxTokenProviding {
    let currentToken: String? = nil

    func prefetch() {}

    func token() async throws -> String {
        throw MapboxTokenError.notConfigured
    }

    func token(replacing rejected: String) async throws -> String {
        throw MapboxTokenError.notConfigured
    }
}
