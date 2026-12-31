//
//  MapTokenViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import Observation

/// Whether the Mapbox map may be created: it needs a token first.
@Observable
final class MapTokenViewModel {
    enum State: Equatable {
        /// Nothing is loading: not asked yet, or the load was cancelled.
        case idle
        case loading
        /// Final, because the provider keeps the token.
        case available
        /// Never `.cancelled`.
        case failed(MapboxTokenError)
    }

    private(set) var state: State

    private let tokens: any MapboxTokenProviding
    /// Not tied to a caller, so that a view that disappears cannot cancel it.
    @ObservationIgnored private var request: Task<Void, Never>?

    init(tokens: any MapboxTokenProviding = InertMapboxTokenProvider()) {
        self.tokens = tokens
        // A known token shows the map at once.
        state = tokens.currentToken == nil ? .idle : .available
    }

    /// `currentToken` is not observable, so call this when another caller may
    /// have fetched it.
    func refresh() {
        guard state != .available, tokens.currentToken != nil else { return }
        state = .available
    }

    /// Fetches the token unless it is known. Also the retry. A call during a
    /// running load waits for that load.
    func load() async {
        // A cached token may be outdated, and the launch refresh may have failed.
        tokens.prefetch()
        refresh()
        guard state != .available else { return }
        if let request {
            await request.value
            return
        }
        state = .loading
        let task = Task {
            await fetch()
            request = nil
        }
        request = task
        await task.value
    }

    private func fetch() async {
        do {
            _ = try await tokens.token()
            state = .available
        } catch {
            let failure = error as? MapboxTokenError ?? .network
            // Another caller may have succeeded meanwhile.
            if tokens.currentToken != nil {
                state = .available
            } else {
                state = failure == .cancelled ? .idle : .failed(failure)
            }
        }
    }
}
