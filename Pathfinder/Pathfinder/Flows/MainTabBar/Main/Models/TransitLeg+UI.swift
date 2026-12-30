//
//  TransitLeg+UI.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension TransitLeg.Kind {
    var title: String {
        switch self {
        case .walk: String(localized: "Walk")
        case .bus: String(localized: "Bus")
        case .trolleybus: String(localized: "Trolleybus")
        case .tram: String(localized: "Tram")
        case .subway: String(localized: "Metro")
        case .rail: String(localized: "Train")
        case .ferry: String(localized: "Ferry")
        case .other: String(localized: "Transit")
        }
    }

    /// SF Symbols. There is none for a trolleybus, so it is a bus with a bolt.
    var systemImages: [String] {
        switch self {
        case .walk: ["figure.walk"]
        case .bus: ["bus.fill"]
        case .trolleybus: ["bus.fill", "bolt.fill"]
        case .tram: ["tram.fill"]
        case .subway: ["tram.tunnel.fill"]
        case .rail: ["train.side.front.car"]
        case .ferry: ["ferry.fill"]
        case .other: ["arrow.triangle.swap"]
        }
    }
}
