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
    private let accessToken: String?

    /// The default session is ephemeral so that no URL is cached on disk.
    init(
        session: any HTTPDataLoading = URLSession(configuration: .ephemeral),
        accessToken: String? = Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String
    ) {
        self.session = session
        self.accessToken = accessToken
    }

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        let request = try request(from: origin, to: destination, mode: mode)
        do {
            try Task.checkCancellation()
            let (data, response) = try await session.load(request)
            try Task.checkCancellation()
            return try await Self.parse(data, response: response, mode: mode)
        } catch {
            throw Task.isCancelled ? RouteError.cancelled : RouteError(error)
        }
    }

    private func request(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) throws -> URLRequest {
        guard let token = accessToken?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty,
              !token.contains("$(")
        else {
            throw RouteError.notConfigured
        }
        guard origin.isValid, destination.isValid else { throw RouteError.invalidRequest }

        // driving-traffic takes live traffic into account.
        let profile: String
        switch mode {
        case .walking: profile = "walking"
        case .driving: profile = "driving-traffic"
        case .transit: throw RouteError.transitUnavailable
        }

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
