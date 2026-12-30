//
//  DownloadKeepingAlive.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Shared by every window, so implementations count holders.
protocol DownloadKeepingAlive {
    /// Adds a holder of what a running download needs.
    /// Pair each call with exactly one `end()`.
    func begin()

    /// Removes the holder added by one `begin()`. The last one releases.
    /// Do not call it without a matching `begin()`: it would release another holder.
    func end()
}
