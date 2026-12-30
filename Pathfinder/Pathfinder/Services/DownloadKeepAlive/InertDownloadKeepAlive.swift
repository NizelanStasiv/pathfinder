//
//  InertDownloadKeepAlive.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Stands in where the app state must not change: unit test host and previews.
struct InertDownloadKeepAlive: DownloadKeepingAlive {
    func begin() {}
    func end() {}
}
