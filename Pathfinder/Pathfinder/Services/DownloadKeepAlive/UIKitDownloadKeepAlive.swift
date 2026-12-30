//
//  UIKitDownloadKeepAlive.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import UIKit

/// Keeps the screen awake and asks for background time, so that the app is not
/// suspended in the middle of a download.
final class UIKitDownloadKeepAlive: NSObject, DownloadKeepingAlive {
    private var holders = 0
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(didBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    func begin() {
        holders += 1
        UIApplication.shared.isIdleTimerDisabled = true
        beginBackgroundTask()
    }

    func end() {
        guard holders > 0 else { return }
        holders -= 1
        guard holders == 0 else { return }
        UIApplication.shared.isIdleTimerDisabled = false
        endBackgroundTask()
    }

    /// An expired background task is replaced once the app is back.
    @objc private func didBecomeActive() {
        guard holders > 0 else { return }
        beginBackgroundTask()
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "OfflineMapDownload") { [weak self] in
            // The system ends the app if an expired task is not ended.
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
