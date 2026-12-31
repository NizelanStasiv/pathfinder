import XCTest
@testable import Pathfinder

@MainActor
final class GoogleURLSchemeTests: XCTestCase {

    private let clientID = "123-abc.apps.googleusercontent.com"

    private func info(_ schemes: [String]...) -> [String: Any] {
        ["CFBundleURLTypes": schemes.map { ["CFBundleURLSchemes": $0] }]
    }

    private func isRegistered(_ clientID: String, _ info: [String: Any]?) -> Bool {
        GoogleURLScheme.isRegistered(clientID: clientID, infoDictionary: info)
    }

    func testReversedClientID_isRegistered() {
        XCTAssertTrue(isRegistered(clientID, info(["com.googleusercontent.apps.123-abc"])))
        XCTAssertTrue(isRegistered(clientID, info(["other"], ["x", "COM.GoogleUserContent.Apps.123-ABC"])))
    }

    func testOtherSchemes_areNotAccepted() {
        XCTAssertFalse(isRegistered(clientID, info([clientID])))
        XCTAssertFalse(isRegistered(clientID, info(["com.googleusercontent.apps.999"])))
        XCTAssertFalse(isRegistered(clientID, info([])))
        XCTAssertFalse(isRegistered(clientID, [:]))
        XCTAssertFalse(isRegistered(clientID, nil))
    }

    func testEmptyClientID_isNotRegistered() {
        XCTAssertFalse(isRegistered("", info([""])))
    }
}

@MainActor
final class GoogleCredentialProviderTests: XCTestCase {

    func testCredential_withoutClientID_throwsNotConfigured() async {
        await assertNotConfigured(GoogleCredentialProvider(clientID: nil))
    }

    func testCredential_withUnregisteredScheme_throwsNotConfigured() async {
        await assertNotConfigured(
            GoogleCredentialProvider(clientID: "123-unregistered.apps.googleusercontent.com")
        )
    }

    func testCredentialWithHint_withoutConfiguration_throwsNotConfigured() async {
        for provider in [
            GoogleCredentialProvider(clientID: nil),
            GoogleCredentialProvider(clientID: "123-unregistered.apps.googleusercontent.com")
        ] {
            do {
                _ = try await provider.credential(hint: "ada@example.com")
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? AuthenticationError, .notConfigured)
            }
        }
    }

    private func assertNotConfigured(
        _ provider: GoogleCredentialProvider,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await provider.credential()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AuthenticationError, .notConfigured, file: file, line: line)
        }
    }
}
