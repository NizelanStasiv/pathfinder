//
//  RouteError+Message.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension RouteError {
    /// `nil` for errors that need no message.
    var message: String? {
        switch self {
        case .cancelled:
            nil
        case .notConfigured:
            String(localized: "Routes are not available in this version of the app.")
        case .network:
            String(localized: "Check your internet connection and try again.")
        case .noRoute:
            String(localized: "No route was found. Try another place or transport.")
        case .transitUnavailable:
            String(localized: "Public transport times are not available for this trip.")
        case .rateLimited:
            String(localized: "Too many requests. Wait a moment and try again.")
        case .invalidRequest:
            String(localized: "This route can't be built. Try a destination closer to you.")
        case .unknown:
            String(localized: "Something went wrong while building the route.")
        }
    }
}
