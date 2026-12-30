//
//  OfflineMapError.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import MapboxMaps

nonisolated enum OfflineMapError: Error, Equatable {
    case cancelled
    case invalidBounds
    case regionTooLarge
    case tileLimitExceeded
    case downloadInProgress
    case network
    /// The disk is full.
    case storage
    case unknown

    init(_ error: any Error) {
        switch error {
        case let error as OfflineMapError:
            self = error
        case is CancellationError:
            self = .cancelled
        case let error as TileRegionError:
            self = switch error {
            case .canceled: .cancelled
            case .diskFull: .storage
            case .tileCountExceeded: .tileLimitExceeded
            case .tilesetDescriptor, .partialLoad: .network
            case .doesNotExist, .other: .unknown
            @unknown default: .unknown
            }
        case let error as StylePackError:
            self = switch error {
            case .canceled: .cancelled
            case .diskFull: .storage
            case .doesNotExist, .other: .unknown
            @unknown default: .unknown
            }
        default:
            let error = error as NSError
            guard error.domain == NSURLErrorDomain else {
                self = .unknown
                return
            }
            self = error.code == NSURLErrorCancelled ? .cancelled : .network
        }
    }
}
