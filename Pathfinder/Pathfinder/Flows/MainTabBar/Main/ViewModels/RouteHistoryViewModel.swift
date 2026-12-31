//
//  RouteHistoryViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation
import Observation

/// The history dropdown on the main screen: its entries, paging and deletion.
@Observable
final class RouteHistoryViewModel {
    static let pageSize = 30

    enum Availability: Equatable {
        case guest
        /// Signed in with nothing to show.
        case empty
        case available
    }

    /// A change of this value restarts the observation.
    struct StreamID: Hashable {
        let userID: String?
        let generation: Int
        /// A new plan changes how many paths to ask for.
        let visibleLimit: Int?
    }

    /// `nil` for a guest.
    private(set) var userID: String?
    /// The last page, which can be longer than the plan shows after a downgrade.
    private var loadedEntries: [RouteHistoryEntry] = []
    private(set) var hasStreamError = false
    private(set) var isRetrying = false
    private(set) var isPresented = false
    /// The entry whose deletion waits for a confirmation.
    private(set) var pendingDeletion: RouteHistoryEntry?
    /// The checkbox of the confirmation, stored only when Delete is confirmed.
    var isDontAskAgainChecked = false
    var hasDeletionFailed = false

    private var generation = 0
    /// Paths older than the last page exist.
    private var hasMore = false
    /// How far the user has paged, regardless of the visible limit.
    @ObservationIgnored private var pagedLimit = pageSize
    /// What the last page was asked with, `nil` before the first one.
    private var loadedLimit: Int?

    private let store: any RouteHistoryStoring
    private let currentUserID: () -> String?
    private let preferences: RouteHistoryPreferences
    private let visibleLimitOfUser: (String) -> Int?

    var streamID: StreamID {
        StreamID(userID: userID, generation: generation, visibleLimit: visibleLimit)
    }

    /// How many of the newest paths may be shown, `nil` for all of them.
    var visibleLimit: Int? {
        userID.flatMap(visibleLimitOfUser)
    }

    /// Newest first, never more than `visibleLimit`. Kept when the stream fails.
    var entries: [RouteHistoryEntry] {
        guard let visibleLimit else { return loadedEntries }
        return Array(loadedEntries.prefix(visibleLimit))
    }

    /// Saved paths exist that the visible limit keeps off the screen.
    var hasHiddenEntries: Bool {
        guard let visibleLimit else { return false }
        // Not the count of entries: a page leaves out unreadable documents.
        return loadedEntries.count > visibleLimit || (hasMore && (loadedLimit ?? 0) >= visibleLimit)
    }

    private var requestedLimit: Int {
        visibleLimit.map { min(pagedLimit, $0) } ?? pagedLimit
    }

    var availability: Availability {
        if userID == nil { return .guest }
        // An error must be reachable even without entries.
        return entries.isEmpty && !hasStreamError ? .empty : .available
    }

    init(
        store: any RouteHistoryStoring = InertRouteHistoryStore(),
        currentUserID: @escaping () -> String? = { nil },
        preferences: RouteHistoryPreferences = RouteHistoryPreferences(),
        visibleLimit: @escaping (String) -> Int? = { _ in nil }
    ) {
        self.store = store
        self.currentUserID = currentUserID
        self.preferences = preferences
        visibleLimitOfUser = visibleLimit
        userID = currentUserID()
    }

    /// The user is not observable, so call this when the screen appears.
    func refreshUser() {
        let id = currentUserID()
        guard id != userID else { return }
        // The paths of one user must never show for another.
        userID = id
        loadedEntries = []
        hasStreamError = false
        isRetrying = false
        hasDeletionFailed = false
        pagedLimit = Self.pageSize
        hasMore = false
        loadedLimit = nil
        close()
    }

    /// Runs until the calling task is cancelled. Restart it when `streamID` changes.
    func observe() async {
        refreshUser()
        guard let userID else { return }
        let limit = requestedLimit
        do {
            for try await page in store.entries(for: userID, limit: limit) {
                guard !Task.isCancelled, userID == self.userID else { return }
                apply(page, limit: limit)
            }
        } catch {
            guard !Task.isCancelled, userID == self.userID else { return }
            // The store logs it.
            hasStreamError = true
            isRetrying = false
        }
    }

    /// Call when the last row comes into view.
    func loadMore() {
        // Nothing more while a page of another limit is on the way.
        guard hasMore, !hasStreamError, loadedLimit == requestedLimit else { return }
        // A longer page than the visible limit is never asked for.
        if let visibleLimit, pagedLimit >= visibleLimit { return }
        pagedLimit += Self.pageSize
        generation += 1
    }

    /// The error stays until a page arrives, so that the panel does not close.
    func retry() {
        guard hasStreamError, !isRetrying else { return }
        isRetrying = true
        generation += 1
    }

    func togglePanel() {
        if isPresented {
            close()
        } else if availability == .available {
            isPresented = true
        }
    }

    func close() {
        isPresented = false
        pendingDeletion = nil
    }

    // MARK: - Deletion

    /// Deletes at once if the user chose not to be asked.
    func requestDeletion(of entry: RouteHistoryEntry) async {
        if preferences.skipsDeleteConfirmation {
            await delete(entry)
        } else {
            isDontAskAgainChecked = false
            pendingDeletion = entry
        }
    }

    func confirmDeletion() async {
        guard let entry = pendingDeletion else { return }
        pendingDeletion = nil
        if isDontAskAgainChecked {
            preferences.skipsDeleteConfirmation = true
        }
        await delete(entry)
    }

    func cancelDeletion() {
        pendingDeletion = nil
    }

    /// The stream removes the row, so nothing is removed here.
    private func delete(_ entry: RouteHistoryEntry) async {
        guard let userID else { return }
        do {
            try await store.delete(id: entry.id, for: userID)
        } catch {
            guard userID == self.userID else { return }
            hasDeletionFailed = true
        }
    }

    private func apply(_ page: RouteHistoryPage, limit: Int) {
        loadedEntries = page.entries
        hasMore = page.hasMore
        loadedLimit = limit
        hasStreamError = false
        isRetrying = false
        if entries.isEmpty {
            close()
        }
    }
}
