//
//  TravelMode.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

nonisolated enum TravelMode: CaseIterable, Identifiable, Sendable {
    case walking
    case driving
    case transit

    var id: Self { self }
}
