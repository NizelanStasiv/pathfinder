//
//  InertPremiumStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

/// Stands in where Firebase must not be touched: unit test host and previews.
struct InertPremiumStore: PremiumStoring {
    func premiumPlan(for userID: String) async throws -> PremiumPlan? { nil }

    func setPremiumPlan(_ plan: PremiumPlan, for userID: String) async throws {}

    func removePremiumPlan(for userID: String) async throws {}
}
