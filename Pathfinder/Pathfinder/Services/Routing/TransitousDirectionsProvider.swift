//
//  TransitousDirectionsProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Public transport journeys from Transitous (MOTIS 2). The usage policy asks
/// for light use and an identifying User-Agent: one request per call, no retry
/// or polling. The URL holds the user's location, so never log it.
struct TransitousDirectionsProvider: RouteProviding {
    /// Where the Transitous operators can reach the app's authors.
    private static let contact = "https://github.com/NizelanStasiv/pathfinder"
    private static let timeout: TimeInterval = 20

    private let session: any HTTPDataLoading
    private let appVersion: String

    /// The default session is ephemeral so that no URL is cached on disk.
    init(
        session: any HTTPDataLoading = URLSession(configuration: .ephemeral),
        appVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    ) {
        self.session = session
        self.appVersion = appVersion ?? "unknown"
    }

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        guard mode == .transit else { throw RouteError.unknown }
        let request = try request(from: origin, to: destination)
        do {
            try Task.checkCancellation()
            let (data, response) = try await session.load(request)
            try Task.checkCancellation()
            return try await Self.parse(data, response: response)
        } catch {
            throw Task.isCancelled ? RouteError.cancelled : RouteError(error)
        }
    }

    private func request(from origin: GeoPoint, to destination: GeoPoint) throws -> URLRequest {
        guard origin.isValid, destination.isValid else { throw RouteError.invalidRequest }

        // Latitude first, unlike Mapbox. No locale, so always a decimal point.
        let place = { (point: GeoPoint) in String(format: "%.6f,%.6f", point.latitude, point.longitude) }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.transitous.org"
        components.path = "/api/v5/plan"
        components.queryItems = [
            URLQueryItem(name: "fromPlace", value: place(origin)),
            URLQueryItem(name: "toPlace", value: place(destination))
        ]
        guard let url = components.url else { throw RouteError.unknown }

        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        request.setValue("Pathfinder/\(appVersion) (\(Self.contact))", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Runs off the main actor: bodies reach hundreds of kilobytes.
    @concurrent
    private nonisolated static func parse(_ data: Data, response: URLResponse) async throws -> TravelRoute {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw RouteError.unknown }
        switch status {
        case 200..<300: return try TransitousRouteParser.route(from: data)
        case 400, 422: throw RouteError.invalidRequest
        case 401, 403: throw RouteError.notConfigured
        // Sent for places the service cannot use.
        case 404: throw RouteError.transitUnavailable
        case 429: throw RouteError.rateLimited
        case 500...: throw RouteError.network
        default: throw RouteError.unknown
        }
    }
}
