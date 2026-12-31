import FirebaseFirestore
import XCTest
@testable import Pathfinder

@MainActor
final class UserDocumentTests: XCTestCase {

    private let empty = AuthenticatedUser.stub(displayName: nil, email: nil, photoURL: nil, createdAt: nil)

    func testSignInFields_fullUser_containsEveryValue() {
        let fields = UserDocument.signInFields(for: .stub(), provider: .google)

        XCTAssertEqual(fields["displayName"] as? String, "Ada")
        XCTAssertEqual(fields["email"] as? String, "ada@example.com")
        XCTAssertEqual(fields["photoURL"] as? String, "https://example.com/ada.png")
        XCTAssertEqual(fields["provider"] as? String, "google")
        XCTAssertEqual(fields["createdAt"] as? Timestamp, Timestamp(date: Date(timeIntervalSince1970: 1_000)))
        XCTAssertTrue(fields["lastActiveAt"] is FieldValue)
    }

    func testSignInFields_missingValues_areOmitted() {
        let fields = UserDocument.signInFields(for: empty, provider: .google)

        XCTAssertEqual(Set(fields.keys), ["lastActiveAt", "provider"])
    }

    func testActivityFields_neverContainProfileValues() {
        let fields = UserDocument.activityFields(for: .stub(), provider: .google)

        XCTAssertEqual(Set(fields.keys), ["lastActiveAt", "provider", "createdAt"])
    }

    func testActivityFields_missingValues_areOmitted() {
        let fields = UserDocument.activityFields(for: empty, provider: nil)

        XCTAssertEqual(Set(fields.keys), ["lastActiveAt"])
    }

    func testFieldSet_equalsFirestoreRulesAllowList() throws {
        let allowed = try rulesList(after: #"hasOnly\(\s*\["#)
        let written = UserDocument.signInFields(for: .stub(), provider: .google).keys

        XCTAssertEqual(Set(written), allowed)
    }

    func testProviderValuesAndRequiredFields_matchFirestoreRules() throws {
        let providers = AuthenticationProvider.allCases.map(\.rawValue)
        XCTAssertEqual(providers, ["google"])
        XCTAssertTrue(try rulesText().contains("data.provider == 'google'"))
        XCTAssertEqual(try rulesList(after: #"hasAll\(\["#), ["lastActiveAt"])
        XCTAssertEqual(UserDocument.collection, "users")
    }

    func testRules_letOnlyTheOwnerDeleteTheDocument() throws {
        let rules = try rulesText()

        XCTAssertTrue(rules.contains("allow delete: if isOwner(userId);"))
        XCTAssertEqual(rules.components(separatedBy: "allow delete").count, 2)
    }

    private func rulesText() throws -> String {
        var root = URL(filePath: #filePath)
        // Authentication, Services, PathfinderTests, Pathfinder, repository.
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appending(path: "firestore.rules"), encoding: .utf8)
    }

    /// Quoted items of the list that starts after `pattern` in firestore.rules.
    private func rulesList(after pattern: String) throws -> Set<String> {
        let rules = try rulesText()
        let start = try XCTUnwrap(rules.range(of: pattern, options: .regularExpression))
        let list = rules[start.upperBound...].prefix { $0 != "]" }
        let parts = list.split(separator: "'", omittingEmptySubsequences: false)
        return Set(parts.enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) })
    }
}
