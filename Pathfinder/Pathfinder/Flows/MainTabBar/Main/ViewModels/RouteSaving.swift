//
//  RouteSaving.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation
import Observation

/// Saving the live route on the map: what was handed to the store, whether the
/// user still has to choose, and whether the save failed.
@Observable
final class RouteSaving {
    private struct Path: Equatable {
        let route: TravelRoute
        let id: UUID
        let destination: GeoPoint
    }

    private struct Handover: Equatable {
        let path: Path
        let userID: String
    }

    private struct Attempt {
        let handover: Handover
        let number: Int
        /// `savingActivations` when it started.
        let activation: Int
    }

    /// A signed-in user who never chose is asked about the route on the map.
    private(set) var isOfferVisible = false
    /// The route on the map was not saved.
    private(set) var hasFailed = false
    /// `false` when the failed route can never be saved.
    private(set) var canRetry = true

    /// The live route on the map. `nil` without one, and for a saved path.
    @ObservationIgnored private var shown: Path?
    /// The newest save that the store has not yet queued or refused.
    @ObservationIgnored private var pending: Attempt?
    /// The last save the store queued and the server has not rejected.
    @ObservationIgnored private var queued: Attempt?
    /// The failed save of the route on the map.
    @ObservationIgnored private var failed: Attempt?
    @ObservationIgnored private var attempts = 0
    /// Ends when the newest write is queued. Each one waits for the one before it.
    @ObservationIgnored private var task: Task<Void, Never>?

    private let store: any RouteHistoryStoring
    /// `nil` for a guest. Read at the moment of saving.
    private let currentUserID: () -> String?
    /// How many paths the user keeps, `nil` to remove none. Asked after a save.
    private let historyLimit: @MainActor (String) async -> Int?

    init(
        store: any RouteHistoryStoring,
        currentUserID: @escaping () -> String?,
        historyLimit: @escaping @MainActor (String) async -> Int? = { _ in nil }
    ) {
        self.store = store
        self.currentUserID = currentUserID
        self.historyLimit = historyLimit
    }

    /// A requested route has arrived. The store ignores it while saving is off.
    func show(_ route: TravelRoute, id: UUID, destination: GeoPoint) {
        let path = Path(route: route, id: id, destination: destination)
        shown = path
        clearFailure()
        if let userID = currentUserID() {
            save(path, for: userID)
        }
        updateOffer()
    }

    /// The live route left the map.
    func hide() {
        shown = nil
        clearFailure()
        isOfferVisible = false
    }

    /// The choice and the user are not observable, so call this when the screen
    /// appears. Saves the shown route if it was not queued yet. A queued or
    /// failed one is saved again only if saving was turned off and on since,
    /// as the history may have been deleted in between.
    func refresh() {
        updateOffer()
        guard let shown, let userID = currentUserID(), store.isSavingEnabled(for: userID) else {
            clearFailure()
            return
        }
        let handover = Handover(path: shown, userID: userID)
        if let failed, failed.handover == handover,
           failed.activation == store.savingActivations(for: userID) {
            return
        }
        clearFailure()
        if queued?.handover != handover || queued?.activation != store.savingActivations(for: userID) {
            save(shown, for: userID)
        }
    }

    func acceptOffer() {
        guard isOfferVisible, let userID = currentUserID() else { return }
        store.setSavingEnabled(true, for: userID)
        refresh()
    }

    /// Stores "off", so that the question does not come back.
    func declineOffer() {
        guard isOfferVisible, let userID = currentUserID() else { return }
        store.setSavingEnabled(false, for: userID)
        updateOffer()
    }

    func retry() {
        guard hasFailed, canRetry, let shown, let userID = currentUserID() else { return }
        clearFailure()
        save(shown, for: userID)
    }

    private func updateOffer() {
        guard shown != nil, let userID = currentUserID() else {
            isOfferVisible = false
            return
        }
        isOfferVisible = !store.hasChosenSaving(for: userID)
    }

    /// Never delays the route. Does nothing if the newest save still in
    /// progress is this one.
    private func save(_ path: Path, for userID: String) {
        let handover = Handover(path: path, userID: userID)
        guard pending?.handover != handover else { return }
        attempts += 1
        let attempt = Attempt(
            handover: handover,
            number: attempts,
            activation: store.savingActivations(for: userID)
        )
        pending = attempt
        let previous = task
        task = Task { [weak self, store] in
            await previous?.value
            do {
                let write = try await store.save(
                    path.route,
                    id: path.id,
                    destination: path.destination,
                    for: userID
                )
                self?.finish(attempt, with: write)
            } catch {
                // The store logs it.
                self?.fail(attempt, with: error)
            }
        }
    }

    private func finish(_ attempt: Attempt, with write: RouteHistoryWrite) {
        if pending?.number == attempt.number {
            pending = nil
        }
        // A skipped one is left for the next `refresh()`.
        guard write.isQueued else { return }
        queued = attempt
        // Outside the chain: offline the answer takes long to give up on.
        Task { [weak self] in
            do {
                try await write.confirmation()
            } catch {
                self?.fail(attempt, with: error)
                return
            }
            await self?.trim(after: attempt)
        }
    }

    /// Outside the save chain and silent: the route is saved either way.
    private func trim(after attempt: Attempt) async {
        let userID = attempt.handover.userID
        guard currentUserID() == userID,
              let limit = await historyLimit(userID),
              currentUserID() == userID
        else { return }
        // The store logs a failure.
        try? await store.trim(to: limit, keeping: attempt.handover.path.id, for: userID)
    }

    private func fail(_ attempt: Attempt, with error: any Error) {
        if pending?.number == attempt.number {
            pending = nil
        }
        // A newer write of the same route replaces the rejected one.
        if let queued, queued.handover == attempt.handover {
            guard queued.number <= attempt.number else { return }
            self.queued = nil
        }
        guard pending?.handover != attempt.handover,
              shown == attempt.handover.path,
              currentUserID() == attempt.handover.userID
        else { return }
        failed = attempt
        hasFailed = true
        canRetry = (error as? RouteHistoryError) != .unsupportedRoute
    }

    private func clearFailure() {
        failed = nil
        hasFailed = false
        canRetry = true
    }
}
