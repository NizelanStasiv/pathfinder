//
//  MapboxTokenProviding.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

/// The public Mapbox access token. Every thrown error is a `MapboxTokenError`.
protocol MapboxTokenProviding: AnyObject {
    /// The token the app already has, without waiting. `nil` until the first
    /// successful fetch on this device. Create no Mapbox map while it is `nil`.
    var currentToken: String? { get }

    /// Fetches or refreshes the token in the background, without waiting. Does
    /// nothing once the server has confirmed it during this launch.
    func prefetch()

    /// The current token at once if there is one, otherwise fetches it.
    func token() async throws -> String

    /// Call after Mapbox answered 401 or 403 to `rejected`. Returns a newer
    /// token, which equals `rejected` when the server has no other one.
    func token(replacing rejected: String) async throws -> String
}
