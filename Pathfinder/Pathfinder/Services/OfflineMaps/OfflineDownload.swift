//
//  OfflineDownload.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Synchronization

/// Joins the style pack and tile region loads into one progress stream.
/// SDK callbacks arrive on worker threads, so all state is behind a lock.
nonisolated final class OfflineDownload: Sendable {
    enum Part {
        case stylePack
        case region
    }

    private struct State {
        var stylePack = 0.0
        var region = 0.0
        var reported = 0.0
        var completed: Set<Part> = []
        var isFinished = false
        var isFailed = false
        var loads: [OfflineLoad] = []
    }

    /// The style pack is small compared with the tiles.
    private static let stylePackWeight = 0.1

    let regionID: String
    private let continuation: AsyncThrowingStream<Double, any Error>.Continuation
    /// Runs once if the download does not succeed.
    private let onFailure: @Sendable () -> Void
    private let state = Mutex(State())

    init(
        regionID: String,
        continuation: AsyncThrowingStream<Double, any Error>.Continuation,
        onFailure: @escaping @Sendable () -> Void
    ) {
        self.regionID = regionID
        self.continuation = continuation
        self.onFailure = onFailure
    }

    var isFinished: Bool {
        state.withLock { $0.isFinished }
    }

    /// Keeps the handle of a started load, cancelling it if already too late.
    func attach(_ load: OfflineLoad) {
        let isFailed = state.withLock { state in
            if !state.isFinished { state.loads.append(load) }
            return state.isFailed
        }
        if isFailed { load.cancel() }
    }

    func update(_ part: Part, completed: UInt64, required: UInt64) {
        guard required > 0 else { return }
        let fraction = min(Double(completed) / Double(required), 1)

        state.withLock { state in
            guard !state.isFinished else { return }
            switch part {
            case .stylePack: state.stylePack = fraction
            case .region: state.region = fraction
            }
            let total = state.stylePack * Self.stylePackWeight + state.region * (1 - Self.stylePackWeight)
            // 1 is reserved for the moment both loads have completed.
            let progress = min(total, 0.99)
            guard progress > state.reported else { return }
            state.reported = progress
            continuation.yield(progress)
        }
    }

    func complete(_ part: Part, error: OfflineMapError?) {
        if let error {
            fail(error)
            return
        }
        let isDone = state.withLock { state in
            guard !state.isFinished else { return false }
            state.completed.insert(part)
            guard state.completed.count == 2 else { return false }
            state.isFinished = true
            state.loads = []
            return true
        }
        guard isDone else { return }
        continuation.yield(1)
        continuation.finish()
    }

    /// Cancels both loads and ends the stream with `error`. Later calls do nothing.
    func fail(_ error: OfflineMapError) {
        stop(throwing: error)
    }

    /// Like `fail`, for a consumer that gave up: the stream ends without an error.
    func cancel() {
        stop(throwing: nil)
    }

    private func stop(throwing error: OfflineMapError?) {
        let loads: [OfflineLoad]? = state.withLock { state in
            guard !state.isFinished else { return nil }
            state.isFinished = true
            state.isFailed = true
            defer { state.loads = [] }
            return state.loads
        }
        guard let loads else { return }
        loads.forEach { $0.cancel() }
        // Finished outside the lock: it calls the termination handler at once.
        continuation.finish(throwing: error)
        onFailure()
    }
}
