//
//  PremiumStatus.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import CryptoKit
import Foundation
import Observation

/// The last known plan of each user, cached so that it is there offline.
///
/// A user's plan is unknown (never read, or not recognised), known to be none,
/// or a known plan. The cache keeps the first two apart; `plan(for:)` is `nil`
/// for both.
@Observable
final class PremiumStatus {
    /// Saved paths shown without a plan.
    nonisolated static let freeHistoryLimit = 10
    /// Saved paths shown with `PremiumPlan.pro`.
    nonisolated static let proHistoryLimit = 100

    private static let key = "premium.plans"
    private static let noPlan = "none"

    /// A `PremiumPlan` raw value or `noPlan` under the SHA-256 of each user id.
    /// An unknown user has no entry.
    private var values: [String: String]

    /// Raised when a read that is still running must not be applied any more.
    @ObservationIgnored private var revisions: [String: Int] = [:]
    /// Raised by `forget`, so that a running activation or cancellation caches nothing.
    @ObservationIgnored private var removals: [String: Int] = [:]

    /// Numbers the activations and cancellations as they start.
    @ObservationIgnored private var startedWrites: [String: Int] = [:]
    /// The number of the newest one that changed the status.
    @ObservationIgnored private var appliedWrites: [String: Int] = [:]

    private let store: any PremiumStoring
    private let defaults: UserDefaults?

    /// Without `defaults` the status is kept in memory only, for tests and previews.
    init(store: any PremiumStoring = InertPremiumStore(), defaults: UserDefaults? = nil) {
        self.store = store
        self.defaults = defaults
        values = defaults?.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func plan(for userID: String) -> PremiumPlan? {
        values[Self.hash(of: userID)].flatMap(PremiumPlan.init(rawValue:))
    }

    /// How many of the newest saved paths are shown. Older ones stay stored and
    /// show again with a higher limit. An unknown plan counts as free.
    func historyLimit(for userID: String) -> Int {
        plan(for: userID) == .pro ? Self.proHistoryLimit : Self.freeHistoryLimit
    }

    /// Reads the server. A failure leaves the status as it was, except that an
    /// unrecognised plan makes it unknown; both are thrown.
    @discardableResult
    func refresh(for userID: String) async throws -> PremiumPlan? {
        let key = Self.hash(of: userID)
        let revision = revisions[key, default: 0]
        do {
            let plan = try await store.premiumPlan(for: userID)
            // A write or `forget` since the start is newer than this answer.
            if revision == revisions[key, default: 0] {
                set(plan?.rawValue ?? Self.noPlan, forKey: key)
            }
        } catch PremiumError.unrecognizedPlan {
            if revision == revisions[key, default: 0] {
                set(nil, forKey: key)
            }
            throw PremiumError.unrecognizedPlan
        }
        return self.plan(for: userID)
    }

    /// Changes the status only after the server confirmed the write, except that
    /// an unrecognised stored plan makes it unknown.
    func activate(_ plan: PremiumPlan, for userID: String) async throws {
        try await write(plan.rawValue, for: userID) { [store] in
            try await store.setPremiumPlan(plan, for: userID)
        }
    }

    /// Ends the plan: the user is free again. Changes the status as
    /// `activate(_:for:)` does. Saved paths stay stored.
    func cancel(for userID: String) async throws {
        try await write(Self.noPlan, for: userID) { [store] in
            try await store.removePremiumPlan(for: userID)
        }
    }

    /// Of overlapping writes the one started last wins, in whatever order they
    /// finish. A failed one changes nothing.
    private func write(
        _ value: String,
        for userID: String,
        to server: () async throws -> Void
    ) async throws {
        let key = Self.hash(of: userID)
        let removal = removals[key, default: 0]
        startedWrites[key, default: 0] += 1
        let number = startedWrites[key, default: 0]
        do {
            try await server()
        } catch PremiumError.unrecognizedPlan {
            revisions[key, default: 0] += 1
            set(nil, forKey: key)
            throw PremiumError.unrecognizedPlan
        }
        guard removal == removals[key, default: 0], number > appliedWrites[key, default: 0] else { return }
        appliedWrites[key] = number
        revisions[key, default: 0] += 1
        set(value, forKey: key)
    }

    /// Drops the cached status, such as after the account was deleted.
    func forget(userID: String) {
        let key = Self.hash(of: userID)
        revisions[key, default: 0] += 1
        removals[key, default: 0] += 1
        set(nil, forKey: key)
    }

    private func set(_ value: String?, forKey key: String) {
        values[key] = value
        defaults?.set(values, forKey: Self.key)
    }

    /// Keeps the user id itself out of the defaults.
    private static func hash(of userID: String) -> String {
        SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
