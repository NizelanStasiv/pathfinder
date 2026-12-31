import XCTest
@testable import Pathfinder

/// The sample services behind `-useSampleHistory`.
@MainActor
final class SampleHistoryTests: XCTestCase {

    func testSamplePremiumStore_remembersThePlanPerUser() async throws {
        let store = SamplePremiumStore()
        let before = try await store.premiumPlan(for: "user-1")
        XCTAssertNil(before)

        try await store.setPremiumPlan(.pro, for: "user-1")

        let after = try await store.premiumPlan(for: "user-1")
        let other = try await store.premiumPlan(for: "user-2")
        XCTAssertEqual(after, .pro)
        XCTAssertNil(other)
    }

    func testSamplePremiumStore_removesOnlyThatUsersPlan() async throws {
        let store = SamplePremiumStore()
        try await store.setPremiumPlan(.pro, for: "user-1")
        try await store.setPremiumPlan(.pro, for: "user-2")

        try await store.removePremiumPlan(for: "user-1")

        let removed = try await store.premiumPlan(for: "user-1")
        let other = try await store.premiumPlan(for: "user-2")
        XCTAssertNil(removed)
        XCTAssertEqual(other, .pro)
    }

    func testSampleDependencies_keepAPurchaseAcrossARefresh() async throws {
        let status = AppDependencies.make(
            environment: [:],
            arguments: ["-useInertServices", "-useSampleHistory"]
        ).premiumStatus

        try await status.activate(.pro, for: "user-1")
        let plan = try await status.refresh(for: "user-1")

        XCTAssertEqual(plan, .pro)
    }
}
