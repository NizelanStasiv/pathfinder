//
//  InertLocationProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Stands in where Core Location must not be touched: unit test host and previews.
struct InertLocationProvider: LocationProviding {
    func updates() -> AsyncStream<LocationSnapshot> {
        AsyncStream {
            $0.yield(LocationSnapshot())
            $0.finish()
        }
    }

    func requestAuthorization() {}
}
