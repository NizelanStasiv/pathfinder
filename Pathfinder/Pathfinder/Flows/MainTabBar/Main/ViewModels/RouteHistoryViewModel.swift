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
    }

    /// `nil` for a guest.
    private(set) var userID: String?
    /// Newest first. Kept when the stream fails.
    private(set) var entries: [RouteHistoryEntry] = []
    private(set) var hasStreamError = false
    private(set) var isRetrying = false
    private(set) var isPresented = false
    /// The entry whose deletion waits for a confirmation.
    private(set) var pendingDeletion: RouteHistoryEntry?
    /// The checkbox of the confirmation, stored only when Delete is confirmed.
    var isDontAskAgainChecked = false
    var hasDeletionFailed = false

    private var generation = 0
    @ObservationIgnored private var limit = pageSize
    @ObservationIgnored private var hasMore = false
    @ObservationIgnored private var isLoadingMore = false

    private let store: any RouteHistoryStoring
    private let currentUserID: () -> String?
    private let preferences: RouteHistoryPreferences

    var streamID: StreamID {
        StreamID(userID: userID, generation: generation)
    }

    var availability: Availability {
        if userID == nil { return .guest }
        // An error must be reachable even without entries.
        return entries.isEmpty && !hasStreamError ? .empty : .available
    }

    init(
        store: any RouteHistoryStoring = InertRouteHistoryStore(),
        currentUserID: @escaping () -> String? = { nil },
        preferences: RouteHistoryPreferences = RouteHistoryPreferences()
    ) {
        self.store = store
        self.currentUserID = currentUserID
        self.preferences = preferences
        userID = currentUserID()
    }

    /// The user is not observable, so call this when the screen appears.
    func refreshUser() {
        let id = currentUserID()
        guard id != userID else { return }
        // The paths of one user must never show for another.
        userID = id
        entries = []
        hasStreamError = false
        isRetrying = false
        hasDeletionFailed = false
        limit = Self.pageSize
        hasMore = false
        isLoadingMore = false
        close()
    }

    /// Runs until the calling task is cancelled. Restart it when `streamID` changes.
    func observe() async {
        refreshUser()
        guard let userID else { return }
        do {
            for try await page in store.entries(for: userID, limit: limit) {
                guard !Task.isCancelled, userID == self.userID else { return }
                apply(page)
            }
        } catch {
            guard !Task.isCancelled, userID == self.userID else { return }
            // The store logs it.
            hasStreamError = true
            isRetrying = false
            isLoadingMore = false
        }
    }

    /// Call when the last row comes into view.
    func loadMore() {
        guard hasMore, !isLoadingMore, !hasStreamError else { return }
        isLoadingMore = true
        limit += Self.pageSize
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

    private func apply(_ page: RouteHistoryPage) {
        entries = page.entries
        hasMore = page.hasMore
        isLoadingMore = false
        hasStreamError = false
        isRetrying = false
        if entries.isEmpty {
            close()
        }
    }
}
