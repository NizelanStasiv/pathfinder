//
//  OfflineMapsViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Observation

@Observable
final class OfflineMapsViewModel {
    private(set) var regions: [OfflineMapRegion] = []
    /// The area offered for download.
    private(set) var selectedBounds: OfflineMapBounds?
    /// From 0 to 1, `nil` while nothing is downloading.
    private(set) var downloadProgress: Double?
    /// A failed download or deletion.
    private(set) var errorMessage: String?
    private(set) var listErrorMessage: String?
    /// A download failed while the sheet was closed.
    private(set) var hasUnseenDownloadFailure = false
    var name = ""

    private let provider: any OfflineMapProviding
    private let keepAlive: any DownloadKeepingAlive
    @ObservationIgnored private(set) var isSheetOpen = false
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    /// Identifies the newest download, so a cancelled one cannot touch it.
    @ObservationIgnored private var downloadNumber = 0
    @ObservationIgnored private var loadNumber = 0

    var isDownloading: Bool {
        downloadProgress != nil
    }

    var canDownload: Bool {
        guard let selectedBounds, !isDownloading else { return false }
        return selectedBounds.isValid && !selectedBounds.isTooLarge
    }

    /// `nil` when there is no valid area.
    var estimatedArea: Double? {
        guard let selectedBounds, selectedBounds.isValid else { return nil }
        return selectedBounds.areaSquareKilometres
    }

    /// Why the selected area cannot be downloaded.
    var areaProblem: String? {
        guard let selectedBounds, selectedBounds.isValid else {
            return OfflineMapError.invalidBounds.message
        }
        return selectedBounds.isTooLarge ? OfflineMapError.regionTooLarge.message : nil
    }

    /// "Map area N" with the first N that no stored region uses.
    var defaultName: String {
        let taken = Set(regions.map(\.name))
        var number = 1
        while taken.contains(String(localized: "Map area \(number)")) {
            number += 1
        }
        return String(localized: "Map area \(number)")
    }

    init(
        provider: any OfflineMapProviding = InertOfflineMapProvider(),
        keepAlive: any DownloadKeepingAlive = InertDownloadKeepAlive()
    ) {
        self.provider = provider
        self.keepAlive = keepAlive
    }

    isolated deinit {
        if let downloadTask {
            downloadTask.cancel()
            keepAlive.end()
        }
    }

    func sheetOpened() {
        isSheetOpen = true
        hasUnseenDownloadFailure = false
    }

    /// The errors were on screen, so they are not shown again.
    func sheetClosed() {
        isSheetOpen = false
        errorMessage = nil
        listErrorMessage = nil
    }

    func select(_ bounds: OfflineMapBounds?) {
        selectedBounds = bounds
    }

    func load() async {
        loadNumber += 1
        let number = loadNumber
        do {
            let regions = try await provider.regions()
            guard number == loadNumber else { return }
            self.regions = regions
            listErrorMessage = nil
        } catch {
            guard number == loadNumber else { return }
            listErrorMessage = OfflineMapError(error).listMessage
        }
    }

    func download() {
        guard canDownload, let bounds = selectedBounds else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let regionName = trimmed.isEmpty ? defaultName : trimmed

        downloadNumber += 1
        let number = downloadNumber
        errorMessage = nil
        hasUnseenDownloadFailure = false
        downloadProgress = 0
        keepAlive.begin()
        downloadTask = Task { [weak self, provider] in
            do {
                for try await progress in provider.download(name: regionName, bounds: bounds) {
                    self?.report(progress, of: number)
                }
                // A cancelled loop ends without an error.
                guard !Task.isCancelled else { return }
                await self?.finishDownload(number)
            } catch {
                self?.failDownload(number, with: error)
            }
        }
    }

    func cancelDownload() {
        guard let downloadTask else { return }
        downloadTask.cancel()
        downloadNumber += 1
        endDownload()
    }

    func delete(_ region: OfflineMapRegion) async {
        errorMessage = nil
        do {
            try await provider.remove(region.id)
        } catch {
            errorMessage = OfflineMapError(error).deletionMessage
        }
        await load()
    }

    private func report(_ progress: Double, of number: Int) {
        guard number == downloadNumber else { return }
        downloadProgress = progress
    }

    private func finishDownload(_ number: Int) async {
        guard number == downloadNumber else { return }
        endDownload()
        name = ""
        await load()
    }

    private func failDownload(_ number: Int, with error: any Error) {
        guard number == downloadNumber else { return }
        endDownload()
        errorMessage = OfflineMapError(error).message
        hasUnseenDownloadFailure = !isSheetOpen && errorMessage != nil
    }

    /// Every way a download stops goes through here.
    private func endDownload() {
        downloadTask = nil
        downloadProgress = nil
        keepAlive.end()
    }
}
