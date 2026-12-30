//
//  MainTabBarViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Observation

@Observable
final class MainTabBarViewModel {
    var selectedTab: MainTab

    init(selectedTab: MainTab = .main) {
        self.selectedTab = selectedTab
    }
}
