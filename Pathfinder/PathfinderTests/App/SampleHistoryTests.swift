import XCTest
@testable import Pathfinder

/// The sample services behind `-useSampleHistory`.
@MainActor
final class SampleHistoryTests: XCTestCase {

    private func ids(_ store: SampleRouteHistoryStore) async throws -> [UUID] {
        var pages = store.entries(for: "user", limit: 200).makeAsyncIterator()
        let page = try await pages.next()
        return try XCTUnwrap(page).entries.map(\.id)
    }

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

    func testSampleDependencies_keepAPurchaseAcrossARefresh() async throws {
        let status = AppDependencies.make(
            environment: [:],
            arguments: ["-useInertServices", "-useSampleHistory"]
        ).premiumStatus

        try await status.activate(.pro, for: "user-1")
        let plan = try await status.refresh(for: "user-1")

        XCTAssertEqual(plan, .pro)
    }

    func testSampleHistoryTrim_removesTheOldestAndKeepsTheNamedPath() async throws {
        let store = SampleRouteHistoryStore(count: 5)
        let before = try await ids(store)
        // The oldest one is named.
        let oldest = try XCTUnwrap(before.last)

        try await store.trim(to: 3, keeping: oldest, for: "user")

        let after = try await ids(store)
        XCTAssertEqual(after, [before[0], before[1], oldest])
    }

    func testSampleHistoryTrim_removesNothingWhenItShouldNot() async throws {
        let store = SampleRouteHistoryStore(count: 3)
        let before = try await ids(store)

        try await store.trim(to: 3, keeping: before[0], for: "user")
        try await store.trim(to: 0, keeping: before[0], for: "user")
        try await store.trim(to: 1, keeping: UUID(), for: "user")
        store.setSavingEnabled(false, for: "user")
        try await store.trim(to: 1, keeping: before[0], for: "user")

        let after = try await ids(store)
        XCTAssertEqual(after, before)
    }
}
