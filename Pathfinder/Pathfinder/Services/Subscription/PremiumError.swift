//
//  PremiumError.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

nonisolated enum PremiumError: Error, Equatable {
    /// A plan is stored, but this version of the app does not know it.
    case unrecognizedPlan
}
