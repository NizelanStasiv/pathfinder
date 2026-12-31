//
//  MapboxDirectionsProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Walking and driving routes from the Mapbox Directions API v5.
/// Never log the request or its URL: the query carries the access token.
struct MapboxDirectionsProvider: RouteProviding {
    private static let timeout: TimeInterval = 15

    private let session: any HTTPDataLoading
    private let tokens: any MapboxTokenProviding

    /// The default session is ephemeral so that no URL is cached on disk.
    init(
        session: any HTTPDataLoading = URLSession(configuration: .ephemeral),
        tokens: any MapboxTokenProviding
    ) {
        self.session = session
        self.tokens = tokens
    }

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        let profile = try Self.profile(for: mode)
        guard origin.isValid, destination.isValid else { throw RouteError.invalidRequest }

        do {
            try Task.checkCancellation()
            let token = try await tokens.token()
            var (data, response) = try await load(profile, from: origin, to: destination, token: token)
            // The cached token may have been rotated: one retry with a new one.
            if Self.isRejection(response),
               let newToken = try? await tokens.token(replacing: token),
               newToken != token {
                (data, response) = try await load(profile, from: origin, to: destination, token: newToken)
            }
            return try await Self.parse(data, response: response, mode: mode)
        } catch {
            throw Task.isCancelled ? RouteError.cancelled : Self.routeError(error)
        }
    }

    private func load(
        _ profile: String,
        from origin: GeoPoint,
        to destination: GeoPoint,
        token: String
    ) async throws -> (Data, URLResponse) {
        let request = try request(profile, from: origin, to: destination, token: token)
        try Task.checkCancellation()
        let reply = try await session.load(request)
        try Task.checkCancellation()
        return reply
    }

    private static func profile(for mode: TravelMode) throws -> String {
        // driving-traffic takes live traffic into account.
        switch mode {
        case .walking: "walking"
        case .driving: "driving-traffic"
        case .transit: throw RouteError.transitUnavailable
        }
    }

    private static func isRejection(_ response: URLResponse) -> Bool {
        let status = (response as? HTTPURLResponse)?.statusCode
        return status == 401 || status == 403
    }

    private static func routeError(_ error: any Error) -> RouteError {
        switch error as? MapboxTokenError {
        case .cancelled: .cancelled
        case .network: .network
        case .notConfigured: .notConfigured
        case nil: RouteError(error)
        }
    }

    private func request(
        _ profile: String,
        from origin: GeoPoint,
        to destination: GeoPoint,
        token: String
    ) throws -> URLRequest {
        // String(format:) without a locale always uses a decimal point.
        let coordinates = [origin, destination]
            .map { String(format: "%.6f,%.6f", $0.longitude, $0.latitude) }
            .joined(separator: ";")

        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.mapbox.com"
        components.path = "/directions/v5/mapbox/\(profile)/\(coordinates)"
        components.queryItems = [
            URLQueryItem(name: "geometries", value: "geojson"),
            URLQueryItem(name: "overview", value: "full"),
            URLQueryItem(name: "access_token", value: token)
        ]
        guard let url = components.url else { throw RouteError.unknown }
        return URLRequest(url: url, timeoutInterval: Self.timeout)
    }

    /// Runs off the main actor: a full overview can hold thousands of points.
    @concurrent
    private nonisolated static func parse(
        _ data: Data,
        response: URLResponse,
        mode: TravelMode
    ) async throws -> TravelRoute {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw RouteError.unknown }
        switch status {
        case 401, 403: throw RouteError.notConfigured
        case 429: throw RouteError.rateLimited
        case 500...: throw RouteError.network
        default: break
        }

        guard let body = try? JSONDecoder().decode(DirectionsResponse.self, from: data) else {
            throw RouteError.unknown
        }
        switch body.code {
        case "Ok": break
        case "NoRoute", "NoSegment": throw RouteError.noRoute
        case "InvalidInput": throw RouteError.invalidRequest
        default: throw RouteError.unknown
        }
        guard (200..<300).contains(status) else { throw RouteError.unknown }
        guard let route = body.routes?.first else { throw RouteError.noRoute }

        let geometry = try route.geometry.coordinates.map { pair in
            guard pair.count >= 2 else { throw RouteError.unknown }
            return GeoPoint(latitude: pair[1], longitude: pair[0])
        }
        guard !geometry.isEmpty else { throw RouteError.noRoute }

        return TravelRoute(mode: mode, geometry: geometry, duration: route.duration, distance: route.distance)
    }
}
