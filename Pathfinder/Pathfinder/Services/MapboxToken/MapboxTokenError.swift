//
//  MapboxTokenError.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

/// Carries no associated values on purpose: nothing about the token may travel
/// with an error.
nonisolated enum MapboxTokenError: Error, Equatable {
    case cancelled
    case network
    /// The server has no usable public token, or the parameter is not published.
    case notConfigured
}
