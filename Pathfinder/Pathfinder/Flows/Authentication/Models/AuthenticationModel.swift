//
//  AuthenticationModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated struct AuthenticationModel: Equatable {
    let title: String
    let description: String
    /// What a guest goes without.
    var limitationsNote = String(localized: "Without signing in, some features do not work, such as saving your path history.")
}
