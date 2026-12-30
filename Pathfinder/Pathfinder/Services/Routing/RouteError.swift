//
//  RouteError.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Carries no associated values on purpose: request URLs contain the access
/// token or the user's location and must never travel with an error.
nonisolated enum RouteError: Error, Equatable {
    case cancelled
    case notConfigured
    case network
    case noRoute
    case transitUnavailable
    case rateLimited
    /// The service rejected the points, for example because they are too far apart.
    case invalidRequest
    case unknown

    init(_ error: any Error) {
        if let error = error as? RouteError {
            self = error
        } else if error is CancellationError {
            self = .cancelled
        } else {
            self = Self.map(error as NSError)
        }
    }

    private static func map(_ error: NSError) -> RouteError {
        switch (error.domain, error.code) {
        case (NSURLErrorDomain, NSURLErrorCancelled):
            return .cancelled
        case (NSURLErrorDomain, _):
            return .network
        default:
            guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else {
                return .unknown
            }
            return map(underlying)
        }
    }
}
