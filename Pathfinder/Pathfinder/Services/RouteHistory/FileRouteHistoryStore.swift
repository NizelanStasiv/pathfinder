//
//  FileRouteHistoryStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import CryptoKit
import Foundation
import os

/// `RouteHistoryStoring` with one JSON file per route:
/// `<base>/RouteHistory/<SHA-256 of the user id>/<route id>.json`.
/// Dates are milliseconds since 1970.
struct FileRouteHistoryStore: RouteHistoryStoring {
    private let defaults: UserDefaults
    private let files: RouteHistoryFiles

    init(baseURL: URL = .applicationSupportDirectory, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        files = RouteHistoryFiles(
            root: baseURL.appending(path: "RouteHistory", directoryHint: .isDirectory),
            defaults: defaults
        )
    }

    func isSavingEnabled(for userID: String) -> Bool {
        defaults.bool(forKey: RouteHistoryFiles.preferenceKey(for: userID))
    }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
        defaults.set(isEnabled, forKey: RouteHistoryFiles.preferenceKey(for: userID))
    }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String,
        limit: Int?
    ) async throws {
        try await files.save(route, id: id, destination: destination, for: userID, limit: limit)
    }

    func usage(for userID: String) async throws -> RouteHistoryUsage {
        try await files.usage(for: userID)
    }

    func deleteAll(for userID: String) async throws {
        try await files.deleteAll(for: userID)
    }
}

/// All disk work. No method suspends, so each one finishes before the next starts.
private actor RouteHistoryFiles {
    private let root: URL
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "RouteHistory")

    init(root: URL, defaults: UserDefaults) {
        self.root = root
        self.defaults = defaults
    }

    nonisolated static func preferenceKey(for userID: String) -> String {
        "routeHistory.isSavingEnabled.\(folderName(for: userID))"
    }

    /// Safe in a path, and keeps the user id itself off the disk.
    private nonisolated static func folderName(for userID: String) -> String {
        SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String,
        limit: Int?
    ) throws {
        // Checked here so that a save queued before `deleteAll` cannot recreate data.
        guard defaults.bool(forKey: Self.preferenceKey(for: userID)) else { return }
        try logged("Save") {
            let record = RouteHistoryRecord(route: route, id: id, destination: destination, savedAt: .now)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            let data = try encoder.encode(record)

            let folder = folder(for: userID)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try excludeFromBackup(root)
            try data.write(
                to: folder.appending(path: "\(id.uuidString).json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        }
        if let limit {
            // The route is saved by now, so a failure is only logged.
            try? logged("Trimming") {
                try trim(folder(for: userID), to: limit, keeping: "\(id.uuidString).json")
            }
        }
    }

    /// Age is the file's modification date, which spares decoding every record.
    private func trim(_ folder: URL, to limit: Int, keeping savedName: String) throws {
        let others = try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != savedName }
            .map { file in
                let values = try file.resourceValues(forKeys: [.contentModificationDateKey])
                return (url: file, date: values.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
        // The saved record takes one of the places.
        for record in others.dropFirst(max(limit - 1, 0)) {
            try FileManager.default.removeItem(at: record.url)
        }
    }

    func usage(for userID: String) throws -> RouteHistoryUsage {
        try logged("Usage") {
            let contents: [URL]
            do {
                contents = try FileManager.default.contentsOfDirectory(
                    at: folder(for: userID),
                    includingPropertiesForKeys: [.fileSizeKey]
                )
            } catch CocoaError.fileReadNoSuchFile {
                return RouteHistoryUsage()
            }
            return try contents
                .filter { $0.pathExtension == "json" }
                .reduce(into: RouteHistoryUsage()) { usage, file in
                    usage.count += 1
                    usage.sizeInBytes += Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
                }
        }
    }

    func deleteAll(for userID: String) throws {
        // First, so that saving stops even if removing the files fails.
        defaults.removeObject(forKey: Self.preferenceKey(for: userID))
        try logged("Deletion") {
            do {
                try FileManager.default.removeItem(at: folder(for: userID))
            } catch CocoaError.fileNoSuchFile {
                // Nothing was stored.
            }
        }
    }

    private func folder(for userID: String) -> URL {
        root.appending(path: Self.folderName(for: userID), directoryHint: .isDirectory)
    }

    /// Covers everything inside the folder.
    private func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    /// Domains and codes only: descriptions may contain paths and coordinates.
    private func logged<T>(_ operation: String, _ work: () throws -> T) throws -> T {
        do {
            return try work()
        } catch {
            let error = error as NSError
            logger.error("""
                \(operation, privacy: .public) failed: \
                \(error.domain, privacy: .public) \(error.code, privacy: .public)
                """)
            throw error
        }
    }
}
