//
//  CredentialProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

protocol CredentialProviding {
    func credential() async throws -> ProviderCredential
}
