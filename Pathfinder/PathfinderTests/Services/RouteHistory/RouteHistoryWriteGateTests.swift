import XCTest
@testable import Pathfinder

@MainActor
final class RouteHistoryWriteGateTests: XCTestCase {

    private let gate = RouteHistoryWriteGate()

    func testNewGate_blocksNobody() {
        XCTAssertFalse(gate.isBlocked("a"))
        XCTAssertEqual(gate.generation(of: "a"), 0)
    }

    func testErasure_blocksOnlyThatUserUntilEveryErasureEnds() {
        gate.beginErasure(of: "a")
        gate.beginErasure(of: "a")
        XCTAssertTrue(gate.isBlocked("a"))
        XCTAssertFalse(gate.isBlocked("b"))

        gate.endErasure(of: "a")
        XCTAssertTrue(gate.isBlocked("a"))
        gate.endErasure(of: "a")
        XCTAssertFalse(gate.isBlocked("a"))
    }

    func testExtraEnd_doesNotUnbalanceALaterErasure() {
        gate.endErasure(of: "a")
        gate.beginErasure(of: "a")
        XCTAssertTrue(gate.isBlocked("a"))
        gate.endErasure(of: "a")
        XCTAssertFalse(gate.isBlocked("a"))
    }

    func testAccountDeletion_blocksUntilItEndsAlsoAfterErasures() {
        gate.beginAccountDeletion(of: "a")
        gate.beginErasure(of: "a")
        gate.endErasure(of: "a")
        XCTAssertTrue(gate.isBlocked("a"))

        gate.endAccountDeletion(of: "a")
        XCTAssertFalse(gate.isBlocked("a"))
    }

    /// Work started before a removal is dropped even if the removal has ended.
    func testGeneration_changesWithEveryBeginAndNotWithEnd() {
        gate.beginErasure(of: "a")
        XCTAssertEqual(gate.generation(of: "a"), 1)
        gate.endErasure(of: "a")
        XCTAssertEqual(gate.generation(of: "a"), 1)
        gate.beginAccountDeletion(of: "a")
        gate.endAccountDeletion(of: "a")
        XCTAssertEqual(gate.generation(of: "a"), 2)
        XCTAssertEqual(gate.generation(of: "b"), 0)
    }
}
