//
//  PremiumPlan.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

/// A paid plan. The raw value is what `users/{uid}.premium` stores: keep it in
/// sync with `firestore.rules`.
nonisolated enum PremiumPlan: String, Sendable {
    case pro
}
