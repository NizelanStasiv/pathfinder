import XCTest
@testable import Pathfinder

/// Runs against a fake store and, for persistence, a private defaults suite.
@MainActor
final class PremiumStatusTests: XCTestCase {

    private var store: FakePremiumStore!
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        store = FakePremiumStore()
        suite = "PremiumStatusTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeStatus() -> PremiumStatus {
        PremiumStatus(store: store, defaults: defaults)
    }

    private func assert(
        _ status: PremiumStatus,
        _ userID: String = "user-1",
        plan: PremiumPlan?,
        limit: Int?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(status.plan(for: userID), plan, "plan", file: file, line: line)
        XCTAssertEqual(status.historyLimit(for: userID), limit, "limit", file: file, line: line)
    }

    /// Starts a refresh and returns once the store holds it.
    private func heldRefresh(of status: PremiumStatus) async -> Task<PremiumPlan?, any Error> {
        let reached = expectation(description: "read running")
        store.readGate.onReached = { reached.fulfill() }
        let task = Task { try await status.refresh(for: "user-1") }
        await fulfillment(of: [reached], timeout: 5)
        store.readGate.onReached = nil
        return task
    }

    func testLimits_areTenAndOneHundred() {
        XCTAssertEqual(PremiumStatus.freeHistoryLimit, 10)
        XCTAssertEqual(PremiumStatus.proHistoryLimit, 100)
    }

    func testUnknownUser_hasNoPlanAndNoLimit() {
        assert(makeStatus(), plan: nil, limit: nil)
    }

    func testRefresh_withoutPlan_givesTheFreeLimit() async throws {
        let status = makeStatus()

        let plan = try await status.refresh(for: "user-1")

        XCTAssertNil(plan)
        XCTAssertEqual(store.reads, ["user-1"])
        assert(status, plan: nil, limit: 10)
    }

    func testRefresh_pro_givesTheProLimit() async throws {
        store.plans["user-1"] = .pro
        let status = makeStatus()

        let plan = try await status.refresh(for: "user-1")

        XCTAssertEqual(plan, .pro)
        assert(status, plan: .pro, limit: 100)
    }

    func testRefresh_canTakeThePlanAway() async throws {
        let status = makeStatus()
        try await status.activate(.pro, for: "user-1")
        store.plans = [:]

        try await status.refresh(for: "user-1")

        assert(status, plan: nil, limit: 10)
    }

    func testActivate_writesThenCaches() async throws {
        let status = makeStatus()

        try await status.activate(.pro, for: "user-1")

        XCTAssertEqual(store.writes, [.init(plan: .pro, userID: "user-1")])
        assert(status, plan: .pro, limit: 100)
    }

    func testActivate_doesNotCacheBeforeTheWriteIsConfirmed() async throws {
        let status = makeStatus()
        let reached = expectation(description: "write running")
        store.writeGate.onReached = { reached.fulfill() }
        let activation = Task { try await status.activate(.pro, for: "user-1") }
        await fulfillment(of: [reached], timeout: 5)

        assert(status, plan: nil, limit: nil)
        store.writeGate.open()
        try await activation.value
        assert(status, plan: .pro, limit: 100)
    }

    func testUsers_areIsolated() async throws {
        let status = makeStatus()
        try await status.activate(.pro, for: "user-1")
        try await status.refresh(for: "user-2")

        assert(status, "user-1", plan: .pro, limit: 100)
        assert(status, "user-2", plan: nil, limit: 10)
        assert(status, "user-3", plan: nil, limit: nil)
    }

    func testStatus_persistsIntoANewInstance() async throws {
        let status = makeStatus()
        try await status.activate(.pro, for: "user-1")
        try await status.refresh(for: "user-2")

        let other = makeStatus()

        assert(other, "user-1", plan: .pro, limit: 100)
        assert(other, "user-2", plan: nil, limit: 10)
    }

    func testWithoutDefaults_isKeptInMemoryOnly() async throws {
        let status = PremiumStatus(store: store)
        try await status.activate(.pro, for: "user-1")

        assert(status, plan: .pro, limit: 100)
        assert(PremiumStatus(store: store), plan: nil, limit: nil)
    }

    func testUserID_isNotStored() async throws {
        try await makeStatus().activate(.pro, for: "alice@example.com")

        let stored = try XCTUnwrap(defaults.persistentDomain(forName: suite))
        XCTAssertFalse(stored.isEmpty)
        XCTAssertFalse(String(describing: stored).contains("alice"), "\(stored)")
    }

    func testFailedRefresh_keepsTheState() async throws {
        let status = makeStatus()
        store.readError = AuthenticationError.network

        let states: [(plan: PremiumPlan?, limit: Int?)] = [(nil, nil), (.pro, 100)]
        for expected in states {
            if expected.plan != nil {
                try await status.activate(.pro, for: "user-1")
            }
            do {
                try await status.refresh(for: "user-1")
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? AuthenticationError, .network)
            }
            assert(status, plan: expected.plan, limit: expected.limit)
        }
    }

    func testFailedActivation_keepsTheState() async throws {
        let status = makeStatus()
        store.writeError = AuthenticationError.network

        for limit in [Int?.none, 10] {
            if limit != nil {
                try await status.refresh(for: "user-1")
            }
            do {
                try await status.activate(.pro, for: "user-1")
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? AuthenticationError, .network)
            }
            assert(status, plan: nil, limit: limit)
        }
    }

    func testUnrecognizedPlan_makesTheStatusUnknownAndThrows() async throws {
        let status = makeStatus()
        try await status.refresh(for: "user-1")
        store.readError = PremiumError.unrecognizedPlan

        do {
            try await status.refresh(for: "user-1")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? PremiumError, .unrecognizedPlan)
        }

        assert(status, plan: nil, limit: nil)
        assert(makeStatus(), plan: nil, limit: nil)
    }

    private func assertActivationThrowsUnrecognizedPlan(
        _ status: PremiumStatus,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        store.writeError = PremiumError.unrecognizedPlan
        do {
            try await status.activate(.pro, for: "user-1")
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? PremiumError, .unrecognizedPlan, file: file, line: line)
        }
    }

    func testActivationMeetingAnUnrecognizedPlan_makesNoneUnknownAndThrows() async throws {
        let status = makeStatus()
        try await status.refresh(for: "user-1")
        try await status.refresh(for: "user-2")
        assert(status, plan: nil, limit: 10)

        await assertActivationThrowsUnrecognizedPlan(status)

        assert(status, plan: nil, limit: nil)
        assert(makeStatus(), plan: nil, limit: nil)
        assert(status, "user-2", plan: nil, limit: 10)
    }

    func testStaleRefresh_afterActivationMetAnUnrecognizedPlan_isDropped() async throws {
        let status = makeStatus()
        try await status.refresh(for: "user-1")
        // Held with the answer "no plan", which would bring the free limit back.
        let refresh = await heldRefresh(of: status)

        await assertActivationThrowsUnrecognizedPlan(status)
        store.readGate.open()
        let plan = try await refresh.value

        XCTAssertNil(plan)
        assert(status, plan: nil, limit: nil)
    }

    /// As after going back to a version of the app that lacks a newer plan.
    func testUnknownCachedValue_trimsNothing() async throws {
        try await makeStatus().activate(.pro, for: "user-1")
        let key = "premium.plans"
        let values = try XCTUnwrap(defaults.dictionary(forKey: key))
        defaults.set(values.mapValues { _ in "gold" }, forKey: key)

        assert(makeStatus(), plan: nil, limit: nil)
    }

    func testStaleRefresh_doesNotUndoAnActivation() async throws {
        let status = makeStatus()
        let refresh = await heldRefresh(of: status)

        try await status.activate(.pro, for: "user-1")
        store.readGate.open()
        let plan = try await refresh.value

        XCTAssertEqual(plan, .pro)
        assert(status, plan: .pro, limit: 100)
    }

    func testStaleUnrecognizedPlan_doesNotUndoAnActivation() async throws {
        let status = makeStatus()
        store.readError = PremiumError.unrecognizedPlan
        let refresh = await heldRefresh(of: status)

        try await status.activate(.pro, for: "user-1")
        store.readGate.open()
        _ = await refresh.result

        assert(status, plan: .pro, limit: 100)
    }

    func testStaleRefresh_afterForget_cachesNothing() async throws {
        store.plans["user-1"] = .pro
        let status = makeStatus()
        let refresh = await heldRefresh(of: status)

        status.forget(userID: "user-1")
        store.readGate.open()
        let plan = try await refresh.value

        XCTAssertNil(plan)
        assert(status, plan: nil, limit: nil)
    }

    func testActivationFinishingAfterForget_cachesNothing() async throws {
        let status = makeStatus()
        let reached = expectation(description: "write running")
        store.writeGate.onReached = { reached.fulfill() }
        let activation = Task { try await status.activate(.pro, for: "user-1") }
        await fulfillment(of: [reached], timeout: 5)

        status.forget(userID: "user-1")
        store.writeGate.open()
        try await activation.value

        assert(status, plan: nil, limit: nil)
        assert(makeStatus(), plan: nil, limit: nil)
    }

    func testForgetOfAnotherUser_doesNotDropARunningRefresh() async throws {
        store.plans["user-1"] = .pro
        let status = makeStatus()
        let refresh = await heldRefresh(of: status)

        status.forget(userID: "user-2")
        store.readGate.open()
        _ = try await refresh.value

        assert(status, plan: .pro, limit: 100)
    }

    func testForget_removesOnlyThatUser() async throws {
        let status = makeStatus()
        try await status.activate(.pro, for: "user-1")
        try await status.activate(.pro, for: "user-2")

        status.forget(userID: "user-1")

        assert(status, "user-1", plan: nil, limit: nil)
        assert(makeStatus(), "user-1", plan: nil, limit: nil)
        assert(makeStatus(), "user-2", plan: .pro, limit: 100)
    }

    // MARK: - Confirmed limit

    func testConfirmedLimit_cachedPro_needsNoRead() async throws {
        let status = makeStatus()
        try await status.activate(.pro, for: "user-1")
        store.readError = AuthenticationError.network

        let limit = await status.confirmedHistoryLimit(for: "user-1")

        XCTAssertEqual(limit, 100)
        XCTAssertEqual(store.reads, [])
    }

    func testConfirmedLimit_cachedNoneButProOnTheServer_isThePro() async throws {
        let status = makeStatus()
        try await status.refresh(for: "user-1")
        store.plans["user-1"] = .pro

        let limit = await status.confirmedHistoryLimit(for: "user-1")

        XCTAssertEqual(limit, 100)
        assert(status, plan: .pro, limit: 100)
    }

    func testConfirmedLimit_noPlanOnTheServer_isTheFreeOne() async {
        let status = makeStatus()

        let limit = await status.confirmedHistoryLimit(for: "user-1")

        XCTAssertEqual(limit, 10)
        XCTAssertEqual(store.reads, ["user-1"])
    }

    func testConfirmedLimit_whenTheServerCannotBeRead_isNilDespiteACachedNone() async throws {
        let status = makeStatus()
        try await status.refresh(for: "user-1")

        for error in [AuthenticationError.network as any Error, PremiumError.unrecognizedPlan] {
            store.readError = error

            let limit = await status.confirmedHistoryLimit(for: "user-1")

            XCTAssertNil(limit, "\(error)")
        }
    }

    func testInertStore_hasNoPlan() async throws {
        let status = PremiumStatus()

        let plan = try await status.refresh(for: "user-1")

        XCTAssertNil(plan)
        assert(status, plan: nil, limit: 10)
    }
}
