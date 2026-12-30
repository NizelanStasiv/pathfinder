//
//  GoogleURLScheme.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// GIDSignIn raises an uncatchable exception when the reversed client ID is
/// not a registered URL scheme, so this is checked before calling it.
nonisolated enum GoogleURLScheme {
    static func isRegistered(clientID: String, infoDictionary: [String: Any]?) -> Bool {
        let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        let urlTypes = infoDictionary?["CFBundleURLTypes"] as? [[String: Any]] ?? []

        return !scheme.isEmpty && urlTypes
            .flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            .contains { $0.caseInsensitiveCompare(scheme) == .orderedSame }
    }
}
