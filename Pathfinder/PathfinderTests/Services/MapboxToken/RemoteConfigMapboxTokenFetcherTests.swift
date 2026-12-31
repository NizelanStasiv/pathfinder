import FirebaseRemoteConfig
import XCTest
@testable import Pathfinder

/// Only the static value check and error mapping run: a fetcher instance would need Firebase.
@MainActor
final class RemoteConfigMapboxTokenFetcherTests: XCTestCase {

    func testToken_fromTheServer_isReturned() throws {
        XCTAssertEqual(try RemoteConfigMapboxTokenFetcher.token("pk.a", from: .remote), "pk.a")
    }

    func testToken_emptyOrNotFromTheServer_isNotConfigured() {
        let cases: [(String, RemoteConfigSource)] = [
            ("", .remote), (" \n\t", .remote), ("pk.a", .default), ("pk.a", .static), ("", .static)
        ]
        for (value, source) in cases {
            XCTAssertThrowsError(try RemoteConfigMapboxTokenFetcher.token(value, from: source)) {
                XCTAssertEqual($0 as? MapboxTokenError, .notConfigured, "'\(value)' \(source.rawValue)")
            }
        }
    }

    func testMap_remoteConfigErrors_areNetwork() {
        for code in [RemoteConfigError.throttled, .internalError, .unknown] {
            let error = NSError(domain: RemoteConfigErrorDomain, code: code.rawValue)
            XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(error), .network, "\(code.rawValue)")
        }
    }

    func testMap_tokenError_isKept() {
        for error in [MapboxTokenError.cancelled, .network, .notConfigured] {
            XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(error), error)
        }
    }

    func testMap_cancellation() {
        XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(CancellationError()), .cancelled)
        XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(URLError(.cancelled)), .cancelled)
    }

    func testMap_otherErrors_areNetwork() {
        XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(URLError(.notConnectedToInternet)), .network)
        XCTAssertEqual(RemoteConfigMapboxTokenFetcher.map(NSError(domain: "other", code: 5)), .network)
    }
}
