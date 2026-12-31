import XCTest
@testable import Pathfinder

/// In-memory plans. Reads and writes can be held at their gate by the test.
@MainActor
final class FakePremiumStore: PremiumStoring {
    struct Write: Equatable {
        let plan: PremiumPlan
        let userID: String
    }

    var plans: [String: PremiumPlan] = [:]
    var readError: (any Error)?
    var writeError: (any Error)?
    var removalError: (any Error)?
    let readGate = Gate()
    let writeGate = Gate()
    let removalGate = Gate()
    /// Calls that reached the store, in order.
    private(set) var reads: [String] = []
    private(set) var writes: [Write] = []
    /// Users whose plan was asked to be removed.
    private(set) var removals: [String] = []

    /// The answer is taken when the call starts, so that a held read is stale.
    func premiumPlan(for userID: String) async throws -> PremiumPlan? {
        reads.append(userID)
        let plan = plans[userID]
        let error = readError
        await readGate.pass()
        if let error { throw error }
        return plan
    }

    func setPremiumPlan(_ plan: PremiumPlan, for userID: String) async throws {
        writes.append(Write(plan: plan, userID: userID))
        await writeGate.pass()
        if let writeError { throw writeError }
        plans[userID] = plan
    }

    func removePremiumPlan(for userID: String) async throws {
        removals.append(userID)
        await removalGate.pass()
        if let removalError { throw removalError }
        plans[userID] = nil
    }
}
