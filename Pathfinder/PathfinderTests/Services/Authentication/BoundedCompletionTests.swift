import XCTest
@testable import Pathfinder

@MainActor
final class BoundedCompletionTests: XCTestCase {

    private typealias Finish = @Sendable ((any Error)?) -> Void

    func testSuccess_returns() async throws {
        try await BoundedCompletion.wait(timeout: .seconds(5)) { finish in finish(nil) }
    }

    func testSuccess_fromBackgroundThread_returns() async throws {
        try await BoundedCompletion.wait(timeout: .seconds(5)) { finish in
            DispatchQueue.global().async { finish(nil) }
        }
    }

    func testError_isRethrown() async {
        await assertThrows(URLError.Code.badURL, timeout: .seconds(5)) { finish in finish(URLError(.badURL)) }
    }

    func testNoCallback_timesOutAsNetworkError() async {
        do {
            try await BoundedCompletion.wait(timeout: .milliseconds(50)) { _ in }
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertEqual(error as? AuthenticationError, .network)
        }
    }

    func testLateAndRepeatedCallbacks_areIgnored() async throws {
        var late: Finish?
        do {
            try await BoundedCompletion.wait(timeout: .milliseconds(50)) { late = $0 }
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertEqual(error as? AuthenticationError, .network)
        }
        let finish = try XCTUnwrap(late)

        // A second resume of the continuation would crash the test.
        finish(nil)
        finish(URLError(.badURL))
        try await Task.sleep(for: .milliseconds(100))

        try await BoundedCompletion.wait(timeout: .seconds(5)) { finish in
            finish(nil)
            finish(URLError(.badURL))
        }
        try await Task.sleep(for: .milliseconds(100))
    }

    private func assertThrows(
        _ code: URLError.Code,
        timeout: Duration,
        start: (@escaping Finish) -> Void
    ) async {
        do {
            try await BoundedCompletion.wait(timeout: timeout, for: start)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, code)
        }
    }
}
