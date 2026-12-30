//
//  MainTab.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated enum MainTab: Hashable, CaseIterable, Identifiable {
    case main
    case account
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .main:
            String(localized: "Main")
        case .account:
            String(localized: "Account")
        case .settings:
            String(localized: "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .main:
            "house"
        case .account:
            "person.crop.circle"
        case .settings:
            "gearshape"
        }
    }
}
