//
//  PremiumStoring.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

/// The plan of a user as the backend stores it. Nothing is charged: the
/// subscription is a test one.
protocol PremiumStoring {
    /// Asks the server. `nil` when the user has no plan. Throws
    /// `PremiumError.unrecognizedPlan` when the stored value is not a known one.
    func premiumPlan(for userID: String) async throws -> PremiumPlan?
    /// Returns only after the server confirmed the write. Throws
    /// `PremiumError.unrecognizedPlan` instead of replacing an unknown value.
    func setPremiumPlan(_ plan: PremiumPlan, for userID: String) async throws
    /// Returns only after the server confirmed that no plan is stored. Throws
    /// `PremiumError.unrecognizedPlan` instead of removing an unknown value.
    func removePremiumPlan(for userID: String) async throws
}
