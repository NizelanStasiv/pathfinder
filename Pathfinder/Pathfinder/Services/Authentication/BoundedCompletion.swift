//
//  BoundedCompletion.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Awaits a callback that may never arrive, such as a Firestore write offline.
/// The continuation is resumed once: by the callback or by the timeout.
final class BoundedCompletion {
    private var continuation: CheckedContinuation<Void, any Error>?
    private var timer: Task<Void, Never>?

    /// Throws `AuthenticationError.network` when `timeout` elapses first.
    /// The started operation itself is not cancelled.
    static func wait(
        timeout: Duration,
        for start: (@escaping @Sendable ((any Error)?) -> Void) -> Void
    ) async throws {
        let completion = BoundedCompletion()
        try await withCheckedThrowingContinuation { continuation in
            completion.continuation = continuation
            completion.timer = Task {
                try? await Task.sleep(for: timeout)
                completion.finish(AuthenticationError.network)
            }
            start { error in
                Task { @MainActor in completion.finish(error) }
            }
        }
    }

    private func finish(_ error: (any Error)?) {
        guard let continuation else { return }
        self.continuation = nil
        timer?.cancel()

        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
