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
        let signIn = UserDocument.signInFields(for: .stub(), provider: .google).keys
        let premium = UserDocument.premiumFields(for: .pro).keys

        XCTAssertEqual(Set(signIn).union(premium), allowed)
    }

    func testPremiumFields_holdThePlanAsTextAndTheRequiredDate() {
        let fields = UserDocument.premiumFields(for: .pro)

        XCTAssertEqual(Set(fields.keys), ["premium", "lastActiveAt"])
        XCTAssertEqual(fields["premium"] as? String, "pro")
        XCTAssertTrue(fields["lastActiveAt"] is FieldValue)
    }

    func testPremiumRemovalFields_deleteThePlanAndSetTheRequiredDate() {
        let fields = UserDocument.premiumRemovalFields()

        XCTAssertEqual(Set(fields.keys), ["premium", "lastActiveAt"])
        XCTAssertTrue(fields["premium"] is FieldValue)
        XCTAssertTrue(fields["lastActiveAt"] is FieldValue)
    }

    func testSignInAndActivityFields_neverOverwriteThePlan() {
        XCTAssertNil(UserDocument.signInFields(for: .stub(), provider: .google)[UserDocument.premiumField])
        XCTAssertNil(UserDocument.activityFields(for: .stub(), provider: .google)[UserDocument.premiumField])
    }

    func testPremiumPlan_withoutTheField_isNil() throws {
        XCTAssertNil(try UserDocument.premiumPlan(from: nil))
        XCTAssertNil(try UserDocument.premiumPlan(from: [:]))
        XCTAssertNil(try UserDocument.premiumPlan(from: ["email": "ada@example.com"]))
    }

    func testPremiumPlan_knownValue_isRead() throws {
        XCTAssertEqual(try UserDocument.premiumPlan(from: ["premium": "pro"]), .pro)
    }

    func testPremiumPlan_anyOtherValue_throws() {
        let values: [Any] = ["gold", "PRO", "", "none", 1, true, NSNull()]
        for value in values {
            XCTAssertThrowsError(try UserDocument.premiumPlan(from: ["premium": value]), "\(value)") {
                XCTAssertEqual($0 as? PremiumError, .unrecognizedPlan)
            }
        }
    }

    func testPlanValues_matchFirestoreRules() throws {
        // `PremiumPlan` is not `CaseIterable`: add a new plan here too.
        let plans: [PremiumPlan] = [.pro]

        XCTAssertEqual(Set(plans.map(\.rawValue)), try rulesList(after: #"data\.premium in \["#))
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
