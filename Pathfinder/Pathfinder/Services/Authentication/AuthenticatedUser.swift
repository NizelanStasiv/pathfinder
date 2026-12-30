//
//  AuthenticatedUser.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated struct AuthenticatedUser: Equatable, Sendable {
    let id: String
    let displayName: String?
    let email: String?
    let photoURL: URL?
    let createdAt: Date?
}
