//
//  TravelMode+UI.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension TravelMode {
    var title: String {
        switch self {
        case .walking: String(localized: "Walking")
        case .driving: String(localized: "Car")
        case .transit: String(localized: "Public transport")
        }
    }

    var systemImage: String {
        switch self {
        case .walking: "figure.walk"
        case .driving: "car.fill"
        case .transit: "bus.fill"
        }
    }
}
