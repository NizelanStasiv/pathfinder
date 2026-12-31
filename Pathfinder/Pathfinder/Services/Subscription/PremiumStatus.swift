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
/// or a known plan. `plan(for:)` is `nil` for the first two; `historyLimit(for:)`
/// tells them apart.
@Observable
final class PremiumStatus {
    /// Saved paths kept without a plan.
    nonisolated static let freeHistoryLimit = 10
    /// Saved paths kept with `PremiumPlan.pro`.
    nonisolated static let proHistoryLimit = 100

    private static let key = "premium.plans"
    private static let noPlan = "none"

    /// A `PremiumPlan` raw value or `noPlan` under the SHA-256 of each user id.
    /// An unknown user has no entry.
    private var values: [String: String]

    /// Raised when a read that is still running must not be applied any more.
    @ObservationIgnored private var revisions: [String: Int] = [:]
    /// Raised by `forget`, so that a running activation caches nothing.
    @ObservationIgnored private var removals: [String: Int] = [:]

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

    /// How many saved paths to keep. `nil` while the plan is unknown: nothing is
    /// trimmed then, so that a subscriber never loses paths. From the cache: ask
    /// `confirmedHistoryLimit(for:)` before deleting anything.
    func historyLimit(for userID: String) -> Int? {
        guard let value = values[Self.hash(of: userID)] else { return nil }
        if value == Self.noPlan {
            return Self.freeHistoryLimit
        }
        switch PremiumPlan(rawValue: value) {
        case .pro: return Self.proHistoryLimit
        case nil: return nil
        }
    }

    /// The limit to delete paths by: the server is asked now, so that a cached
    /// "none" never costs the paths of a plan bought on another device. `nil`,
    /// and so nothing to remove, if it cannot be read. A cached Pro is not
    /// checked, as no plan keeps more.
    func confirmedHistoryLimit(for userID: String) async -> Int? {
        if plan(for: userID) == .pro {
            return Self.proHistoryLimit
        }
        do {
            try await refresh(for: userID)
        } catch {
            // The store logs it.
            return nil
        }
        return historyLimit(for: userID)
    }

    /// Reads the server. A failure leaves the status as it was, except that an
    /// unrecognised plan makes it unknown; both are thrown.
    @discardableResult
    func refresh(for userID: String) async throws -> PremiumPlan? {
        let key = Self.hash(of: userID)
        let revision = revisions[key, default: 0]
        do {
            let plan = try await store.premiumPlan(for: userID)
            // An activation or `forget` since the start is newer than this answer.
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
        let key = Self.hash(of: userID)
        let removal = removals[key, default: 0]
        do {
            try await store.setPremiumPlan(plan, for: userID)
        } catch PremiumError.unrecognizedPlan {
            revisions[key, default: 0] += 1
            set(nil, forKey: key)
            throw PremiumError.unrecognizedPlan
        }
        guard removal == removals[key, default: 0] else { return }
        revisions[key, default: 0] += 1
        set(plan.rawValue, forKey: key)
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
