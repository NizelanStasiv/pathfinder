import XCTest
@testable import Pathfinder

@MainActor
final class LegalDocumentTests: XCTestCase {

    func testDocuments_arePrivacyPolicyAndTermsOfUse() {
        XCTAssertEqual(LegalDocument.allCases, [.privacyPolicy, .termsOfUse])
        XCTAssertEqual(LegalDocument.allCases.map(\.title), ["Privacy Policy", "Terms of Use"])
    }

    func testEveryDocument_hasPlaceholderText() {
        for document in LegalDocument.allCases {
            XCTAssertTrue(document.body.hasPrefix("Lorem ipsum"), document.title)
        }
    }
}
