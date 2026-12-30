//
//  HTTPDataLoading.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated protocol HTTPDataLoading: Sendable {
    func load(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPDataLoading {
    nonisolated func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request, delegate: nil)
    }
}
