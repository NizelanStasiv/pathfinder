import XCTest
@testable import Pathfinder

@MainActor
final class JourneyLegTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func leg(length: CGFloat) -> JourneyLeg {
        JourneyLeg(id: 1, route: Route(nodes: [0, 1], points: [.zero, CGPoint(x: length, y: 0)], length: length),
                   startDate: start)
    }

    func testTravelDuration_withinRange_followsSpeed() {
        XCTAssertEqual(leg(length: 450).travelDuration, 3, accuracy: 0.0001)
    }

    func testTravelDuration_forShortAndLongRoutes_isClamped() {
        XCTAssertEqual(leg(length: 0).travelDuration, 1.4)
        XCTAssertEqual(leg(length: 10).travelDuration, 1.4)
        XCTAssertEqual(leg(length: 100_000).travelDuration, 7)
    }

    func testTotalDuration_addsDelayAndPause() {
        XCTAssertEqual(leg(length: 450).totalDuration, 0.7 + 3 + 0.4, accuracy: 0.0001)
    }

    func testTravelProgress_beforeAndDuringDepartureDelay_isZero() {
        let leg = leg(length: 450)

        for offset in [-100, 0, 0.35, 0.7] {
            XCTAssertEqual(leg.travelProgress(at: start + offset), 0, accuracy: 0.000001, "at \(offset)")
        }
        XCTAssertGreaterThan(leg.travelProgress(at: start + 0.8), 0)
    }

    func testTravelProgress_atHalfAndAfterArrival_isHalfThenOne() {
        let leg = leg(length: 450)

        XCTAssertEqual(leg.travelProgress(at: start + 2.2), 0.5, accuracy: 0.000001)
        XCTAssertEqual(leg.travelProgress(at: start + 3.7), 1, accuracy: 0.000001)
        XCTAssertEqual(leg.travelProgress(at: start + 100), 1)
    }

    func testTravelProgress_overTime_isMonotonicAndBounded() {
        let leg = leg(length: 450)

        let values = stride(from: -1.0, through: 6, by: 0.01).map { leg.travelProgress(at: start + $0) }

        XCTAssertTrue(values.allSatisfy { (0...1).contains($0) })
        XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
    }

    func testPreviousLegErasure_runsFromZeroToOneDuringDepartureDelay() {
        let leg = leg(length: 450)

        XCTAssertEqual(leg.previousLegErasure(at: start - 5), 0)
        XCTAssertEqual(leg.previousLegErasure(at: start), 0)
        XCTAssertEqual(leg.previousLegErasure(at: start + 0.35), 0.5, accuracy: 0.000001)
        XCTAssertEqual(leg.previousLegErasure(at: start + 0.7), 1, accuracy: 0.000001)
        XCTAssertEqual(leg.previousLegErasure(at: start + 50), 1)
    }

    func testDelayed_shiftsOnlyTheStartDate() {
        let original = leg(length: 450)

        let delayed = original.delayed(by: 5)

        XCTAssertEqual(delayed.id, original.id)
        XCTAssertEqual(delayed.route, original.route)
        XCTAssertEqual(delayed.startDate, start + 5)
        XCTAssertEqual(delayed.travelProgress(at: start + 7), original.travelProgress(at: start + 2), accuracy: 0.000001)
        XCTAssertEqual(original.delayed(by: 0), original)
    }
}
