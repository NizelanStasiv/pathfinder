import XCTest
@testable import Pathfinder

@MainActor
final class OnboardingViewModelTests: XCTestCase {

    func testInit_withoutArgument_usesDefaultTitle() {
        let viewModel = OnboardingViewModel()

        XCTAssertEqual(viewModel.title, "Find the shortest path")
        XCTAssertEqual(viewModel.model, OnboardingModel(title: "Find the shortest path"))
    }

    func testInit_withModel_exposesInjectedModelAndTitle() {
        let model = OnboardingModel(title: "Injected title")

        let viewModel = OnboardingViewModel(model: model)

        XCTAssertEqual(viewModel.model, model)
        XCTAssertEqual(viewModel.title, "Injected title")
    }

    func testTitle_withEmptyModelTitle_isEmpty() {
        let viewModel = OnboardingViewModel(model: OnboardingModel(title: ""))

        XCTAssertEqual(viewModel.title, "")
    }

    // MARK: - Journey

    func testInit_beforeViewport_hasNoLegs() {
        let viewModel = OnboardingViewModel()

        XCTAssertNil(viewModel.currentLeg)
        XCTAssertNil(viewModel.previousLeg)
    }

    func testUpdateViewport_withValidViewport_createsLegInsideRoutableArea() throws {
        let viewModel = makeViewModel(seed: 1)
        let date = Date(timeIntervalSinceReferenceDate: 500)

        viewModel.updateViewport(Self.phonePortrait, at: date)

        let leg = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertEqual(leg.startDate, date)
        XCTAssertNil(viewModel.previousLeg)
        try assertValid(leg, in: Self.phonePortrait, map: viewModel.map)
    }

    func testAdvance_overManyLegsOnPhonePortrait_continuesFromPreviousDestination() throws {
        try assertContinuousJourney(in: Self.phonePortrait)
    }

    func testAdvance_overManyLegsOnPhoneLandscape_continuesFromPreviousDestination() throws {
        try assertContinuousJourney(in: Self.phoneLandscape)
    }

    func testAdvance_overManyLegsOnPad_continuesFromPreviousDestination() throws {
        try assertContinuousJourney(in: Self.pad)
    }

    func testJourney_withSameSeed_isTheSame() {
        XCTAssertEqual(journey(seed: 42), journey(seed: 42))
        XCTAssertEqual(journey(seed: 42).count, 20)
    }

    func testJourney_withDifferentSeeds_differs() {
        XCTAssertNotEqual(journey(seed: 1), journey(seed: 2))
    }

    func testUpdateViewport_repeatedWithSameSize_keepsTheLegs() {
        let viewModel = makeViewModel(seed: 3)
        viewModel.updateViewport(Self.phonePortrait, at: Date(timeIntervalSinceReferenceDate: 0))
        viewModel.advance(at: Date(timeIntervalSinceReferenceDate: 10))
        let current = viewModel.currentLeg
        let previous = viewModel.previousLeg

        viewModel.updateViewport(Self.phonePortrait, at: Date(timeIntervalSinceReferenceDate: 20))

        XCTAssertEqual(viewModel.currentLeg, current)
        XCTAssertEqual(viewModel.previousLeg, previous)
        XCTAssertNotNil(previous)
    }

    func testUpdateViewport_whenShrunkBelowCurrentLeg_restartsInsideNewArea() throws {
        let viewModel = makeViewModel(seed: 4, map: StreetMapFixtures.line(count: 10, spacing: 100))
        let size = CGSize(width: 1000, height: 1000)
        let wide = JourneyViewport(size: size, routableArea: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        viewModel.updateViewport(wide)
        viewModel.advance()
        let old = try XCTUnwrap(viewModel.currentLeg)
        // Nodes 0...2 only (x = 100, 200, 300).
        let narrow = JourneyViewport(size: size, routableArea: CGRect(x: 0, y: 0, width: 350, height: 200))
        XCTAssertFalse(old.route.points.allSatisfy(narrow.routableArea.contains), "Precondition")
        let date = Date(timeIntervalSinceReferenceDate: 99)

        viewModel.updateViewport(narrow, at: date)

        let leg = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertNotEqual(leg.id, old.id)
        XCTAssertEqual(leg.startDate, date)
        XCTAssertNil(viewModel.previousLeg)
        XCTAssertTrue(leg.route.nodes.allSatisfy { (0...2).contains($0) }, "\(leg.route.nodes)")
    }

    func testUpdateViewport_whenOnlyPreviousLegNoLongerFits_dropsItAndKeepsCurrent() throws {
        // Shrink the area to the bounds of the current leg. A generator seed is
        // searched so that the previous leg does not fit into those bounds.
        let size = Self.phonePortrait.size
        for seed in UInt64(0)..<100 {
            let viewModel = makeViewModel(seed: seed)
            viewModel.updateViewport(Self.phonePortrait)
            viewModel.advance()
            let current = try XCTUnwrap(viewModel.currentLeg)
            let previous = try XCTUnwrap(viewModel.previousLeg)
            let transform = try XCTUnwrap(MapViewportTransform(mapSize: viewModel.map.size, viewSize: size))
            let points = current.route.points.map(transform.viewPoint)
            let bounds = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
                .insetBy(dx: -1, dy: -1)
            guard !previous.route.points.map(transform.viewPoint).allSatisfy(bounds.contains) else { continue }

            viewModel.updateViewport(JourneyViewport(size: size, routableArea: bounds))

            XCTAssertEqual(viewModel.currentLeg, current)
            XCTAssertNil(viewModel.previousLeg)
            return
        }
        XCTFail("No seed produced the needed pair of legs")
    }

    func testUpdateViewport_withUnusableViewport_clearsLegsAndLaterRecovers() {
        let unusable = [
            JourneyViewport(size: .zero, routableArea: .zero),
            JourneyViewport(size: .zero, routableArea: CGRect(x: 0, y: 0, width: 10, height: 10)),
            JourneyViewport(size: Self.phonePortrait.size, routableArea: CGRect(x: 24, y: 100, width: 354, height: 0)),
            JourneyViewport(size: Self.phonePortrait.size, routableArea: CGRect(x: 900, y: 100, width: 50, height: 50)),
        ]
        for viewport in unusable {
            let viewModel = makeViewModel(seed: 5)
            viewModel.updateViewport(Self.phonePortrait)
            viewModel.advance()

            viewModel.updateViewport(viewport)

            XCTAssertNil(viewModel.currentLeg, "\(viewport)")
            XCTAssertNil(viewModel.previousLeg, "\(viewport)")
            viewModel.advance()
            XCTAssertNil(viewModel.currentLeg, "\(viewport)")

            viewModel.updateViewport(Self.phonePortrait)

            XCTAssertNotNil(viewModel.currentLeg, "\(viewport)")
            XCTAssertNil(viewModel.previousLeg, "\(viewport)")
        }
    }

    func testAdvance_withoutLeg_doesNothing() {
        let viewModel = makeViewModel(seed: 6)

        viewModel.advance()

        XCTAssertNil(viewModel.currentLeg)
        XCTAssertNil(viewModel.previousLeg)
    }

    func testUpdateViewport_onMapWithoutStreets_hasNoLeg() {
        let viewModel = makeViewModel(seed: 7, map: StreetMapFixtures.map(
            nodes: [CGPoint(x: 500, y: 500), CGPoint(x: 600, y: 500)], edges: []
        ))

        viewModel.updateViewport(Self.phonePortrait)

        XCTAssertNil(viewModel.currentLeg)
    }

    // MARK: - Pause and resume

    func testResume_afterPause_continuesFromThePausedProgressOnBothLegs() throws {
        let viewModel = try pausableViewModel()
        let current = try XCTUnwrap(viewModel.currentLeg)
        let previous = try XCTUnwrap(viewModel.previousLeg)
        let pauseDate = current.startDate + 1.5
        let resumeDate = pauseDate + 600

        viewModel.pause(at: pauseDate)
        XCTAssertEqual(viewModel.pauseDate, pauseDate)
        viewModel.resume(at: resumeDate)

        XCTAssertNil(viewModel.pauseDate)
        let resumed = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertEqual(resumed.id, current.id)
        XCTAssertEqual(resumed.route, current.route)
        XCTAssertEqual(resumed.startDate, current.startDate + 600)
        XCTAssertGreaterThan(current.travelProgress(at: pauseDate), 0, "Precondition")
        XCTAssertEqual(resumed.travelProgress(at: resumeDate), current.travelProgress(at: pauseDate), accuracy: 0.000001)
        XCTAssertEqual(viewModel.previousLeg, previous.delayed(by: 600))
    }

    func testPause_whenRepeated_keepsTheFirstDate() throws {
        let viewModel = try pausableViewModel()
        let start = try XCTUnwrap(viewModel.currentLeg).startDate

        viewModel.pause(at: start + 1)
        viewModel.pause(at: start + 50)

        XCTAssertEqual(viewModel.pauseDate, start + 1)
        viewModel.resume(at: start + 101)
        XCTAssertEqual(viewModel.currentLeg?.startDate, start + 100)
    }

    func testResume_withoutPause_changesNothing() throws {
        let viewModel = try pausableViewModel()
        let current = viewModel.currentLeg
        let previous = viewModel.previousLeg

        viewModel.resume(at: Date(timeIntervalSinceReferenceDate: 9999))

        XCTAssertEqual(viewModel.currentLeg, current)
        XCTAssertEqual(viewModel.previousLeg, previous)
        XCTAssertNil(viewModel.pauseDate)
    }

    func testAdvance_whilePaused_changesNothing() throws {
        let viewModel = try pausableViewModel()
        let current = viewModel.currentLeg
        let previous = viewModel.previousLeg
        viewModel.pause(at: Date(timeIntervalSinceReferenceDate: 20))

        viewModel.advance(at: Date(timeIntervalSinceReferenceDate: 30))

        XCTAssertEqual(viewModel.currentLeg, current)
        XCTAssertEqual(viewModel.previousLeg, previous)
    }

    func testUpdateViewport_firstLayoutWhilePaused_createsNoLegUntilResume() throws {
        let viewModel = makeViewModel(seed: 8)
        let pauseDate = Date(timeIntervalSinceReferenceDate: 100)
        viewModel.pause(at: pauseDate)

        viewModel.updateViewport(Self.phonePortrait, at: pauseDate + 30)
        XCTAssertNil(viewModel.currentLeg)
        viewModel.resume(at: pauseDate + 60)

        let leg = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertEqual(leg.startDate, pauseDate + 60)
        XCTAssertEqual(leg.travelProgress(at: pauseDate + 60), 0)
        XCTAssertEqual(leg.previousLegErasure(at: pauseDate + 60), 0)
        XCTAssertNil(viewModel.previousLeg)
        try assertValid(leg, in: Self.phonePortrait, map: viewModel.map)
    }

    func testUpdateViewport_narrowThenOriginalWhilePaused_keepsLegAndProgress() throws {
        let viewModel = try lineViewModel()
        let current = try XCTUnwrap(viewModel.currentLeg)
        let previous = try XCTUnwrap(viewModel.previousLeg)
        XCTAssertFalse(current.route.points.allSatisfy(Self.narrowLine.routableArea.contains), "Precondition")
        let pauseDate = current.startDate + 1.5
        viewModel.pause(at: pauseDate)

        viewModel.updateViewport(Self.narrowLine, at: pauseDate + 1)
        viewModel.updateViewport(Self.wideLine, at: pauseDate + 2)
        viewModel.resume(at: pauseDate + 100)

        let resumed = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertEqual(resumed, current.delayed(by: 100))
        XCTAssertEqual(viewModel.previousLeg, previous.delayed(by: 100))
        XCTAssertGreaterThan(current.travelProgress(at: pauseDate), 0, "Precondition")
        XCTAssertEqual(resumed.travelProgress(at: pauseDate + 100), current.travelProgress(at: pauseDate),
                       accuracy: 0.000001)
    }

    func testUpdateViewport_narrowWhilePaused_replacesTheLegOnlyOnResume() throws {
        let viewModel = try lineViewModel()
        let old = try XCTUnwrap(viewModel.currentLeg)
        let previous = viewModel.previousLeg
        XCTAssertFalse(old.route.points.allSatisfy(Self.narrowLine.routableArea.contains), "Precondition")
        let pauseDate = old.startDate + 1
        viewModel.pause(at: pauseDate)

        viewModel.updateViewport(Self.narrowLine, at: pauseDate + 3)

        XCTAssertEqual(viewModel.currentLeg, old)
        XCTAssertEqual(viewModel.previousLeg, previous)

        viewModel.resume(at: pauseDate + 10)

        let leg = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertNotEqual(leg.id, old.id)
        XCTAssertEqual(leg.startDate, pauseDate + 10)
        XCTAssertNil(viewModel.previousLeg)
        XCTAssertTrue(leg.route.points.allSatisfy(Self.narrowLine.routableArea.contains), "\(leg.route.points)")
    }

    func testResume_afterPendingViewportWasApplied_doesNotApplyItAgain() throws {
        let viewModel = try lineViewModel()
        viewModel.pause(at: Date(timeIntervalSinceReferenceDate: 20))
        viewModel.updateViewport(Self.narrowLine)
        viewModel.resume(at: Date(timeIntervalSinceReferenceDate: 30))
        // Back to the wide layout, then travel to a leg that a second use of
        // the narrow viewport would have to replace.
        viewModel.updateViewport(Self.wideLine)
        for _ in 0..<50 where viewModel.currentLeg?.route.points.allSatisfy(Self.narrowLine.routableArea.contains) == true {
            viewModel.advance(at: Date(timeIntervalSinceReferenceDate: 40))
        }
        let current = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertFalse(current.route.points.allSatisfy(Self.narrowLine.routableArea.contains), "Precondition")

        viewModel.pause(at: Date(timeIntervalSinceReferenceDate: 50))
        viewModel.resume(at: Date(timeIntervalSinceReferenceDate: 60))

        XCTAssertEqual(viewModel.currentLeg, current.delayed(by: 10))
    }

    func testResume_withDateBeforePause_doesNotMoveTheLegsBack() throws {
        let viewModel = try pausableViewModel()
        let current = viewModel.currentLeg
        let previous = viewModel.previousLeg
        viewModel.pause(at: Date(timeIntervalSinceReferenceDate: 50))

        viewModel.resume(at: Date(timeIntervalSinceReferenceDate: 40))

        XCTAssertNil(viewModel.pauseDate)
        XCTAssertEqual(viewModel.currentLeg, current)
        XCTAssertEqual(viewModel.previousLeg, previous)
    }

    // MARK: - Fragmented maps

    /// Only the two ends of one street have a route. A hundred other waypoints
    /// sit on dead ends, so a limited number of attempts would miss them.
    func testUpdateViewport_whenAlmostNoStartHasARoute_alwaysFindsOne() {
        var nodes: [CGPoint] = []
        var edges: [(Int, Int)] = []
        var waypoints: [Int] = []
        for index in 0..<100 {
            let origin = CGPoint(x: 50 + CGFloat(index % 10) * 80, y: 50 + CGFloat(index / 10) * 80)
            nodes += [origin, CGPoint(x: origin.x + 20, y: origin.y)]
            edges.append((nodes.count - 2, nodes.count - 1))
            waypoints.append(nodes.count - 2)
        }
        nodes += [CGPoint(x: 100, y: 900), CGPoint(x: 700, y: 900)]
        edges.append((200, 201))
        waypoints += [200, 201]
        let map = StreetMapFixtures.map(nodes: nodes, edges: edges, waypoints: waypoints)
        let size = CGSize(width: 1000, height: 1000)
        let viewport = JourneyViewport(size: size, routableArea: CGRect(origin: .zero, size: size))

        for seed in UInt64(0)..<100 {
            let viewModel = makeViewModel(seed: seed, map: map)

            viewModel.updateViewport(viewport)

            XCTAssertEqual(viewModel.currentLeg.map { Set($0.route.nodes) }, [200, 201], "seed \(seed)")
        }
    }

    // MARK: - Helpers

    private static let wideLine = JourneyViewport(
        size: CGSize(width: 1000, height: 1000),
        routableArea: CGRect(x: 0, y: 0, width: 1000, height: 1000)
    )
    /// Holds only the first three nodes of the line map.
    private static let narrowLine = JourneyViewport(
        size: CGSize(width: 1000, height: 1000),
        routableArea: CGRect(x: 0, y: 0, width: 350, height: 200)
    )

    /// A journey on its second leg along one long street.
    private func lineViewModel() throws -> OnboardingViewModel {
        let viewModel = makeViewModel(seed: 4, map: StreetMapFixtures.line(count: 10, spacing: 100))
        viewModel.updateViewport(Self.wideLine, at: Date(timeIntervalSinceReferenceDate: 0))
        viewModel.advance(at: Date(timeIntervalSinceReferenceDate: 10))
        _ = try XCTUnwrap(viewModel.previousLeg)
        return viewModel
    }

    /// A journey on its second leg, so that there is a previous leg too.
    private func pausableViewModel() throws -> OnboardingViewModel {
        let viewModel = makeViewModel(seed: 9)
        viewModel.updateViewport(Self.phonePortrait, at: Date(timeIntervalSinceReferenceDate: 0))
        viewModel.advance(at: Date(timeIntervalSinceReferenceDate: 10))
        _ = try XCTUnwrap(viewModel.previousLeg)
        return viewModel
    }

    private static let phonePortrait = JourneyViewport(
        size: CGSize(width: 402, height: 874),
        routableArea: CGRect(x: 24, y: 180, width: 354, height: 500)
    )
    private static let phoneLandscape = JourneyViewport(
        size: CGSize(width: 874, height: 402),
        routableArea: CGRect(x: 86, y: 105, width: 702, height: 115)
    )
    private static let pad = JourneyViewport(
        size: CGSize(width: 1032, height: 1376),
        routableArea: CGRect(x: 24, y: 140, width: 984, height: 1050)
    )

    private func makeViewModel(seed: UInt64, map: StreetMap = .city) -> OnboardingViewModel {
        OnboardingViewModel(map: map, randomNumberGenerator: SeededRandomNumberGenerator(seed: seed))
    }

    private func journey(seed: UInt64) -> [[Int]] {
        let viewModel = makeViewModel(seed: seed)
        viewModel.updateViewport(Self.phonePortrait)
        return (0..<20).compactMap { _ in
            defer { viewModel.advance() }
            return viewModel.currentLeg?.route.nodes
        }
    }

    private func assertContinuousJourney(
        in viewport: JourneyViewport,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        for seed in UInt64(1)...3 {
            let viewModel = makeViewModel(seed: seed)
            viewModel.updateViewport(viewport)
            var finished = try XCTUnwrap(viewModel.currentLeg, file: file, line: line)

            for step in 1...150 {
                viewModel.advance()

                let next = try XCTUnwrap(viewModel.currentLeg, "seed \(seed), leg \(step)", file: file, line: line)
                XCTAssertEqual(next.route.nodes.first, finished.route.nodes.last,
                               "seed \(seed), leg \(step)", file: file, line: line)
                XCTAssertEqual(next.id, finished.id + 1, file: file, line: line)
                XCTAssertEqual(viewModel.previousLeg, finished, file: file, line: line)
                try assertValid(next, in: viewport, map: viewModel.map, file: file, line: line)
                finished = next
            }
        }
    }

    private func assertValid(
        _ leg: JourneyLeg,
        in viewport: JourneyViewport,
        map: StreetMap,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let transform = try XCTUnwrap(
            MapViewportTransform(mapSize: map.size, viewSize: viewport.size), file: file, line: line
        )
        // Half a point of slack for the rounding of the map and view round trip.
        let allowed = viewport.routableArea.insetBy(dx: -0.5, dy: -0.5)
        XCTAssertGreaterThan(leg.route.nodes.count, 1, file: file, line: line)
        XCTAssertNotEqual(leg.route.nodes.first, leg.route.nodes.last, file: file, line: line)
        XCTAssertTrue(
            leg.route.points.map(transform.viewPoint).allSatisfy(allowed.contains),
            "Leg \(leg.id) leaves the routable area", file: file, line: line
        )
        for step in zip(leg.route.nodes, leg.route.nodes.dropFirst()) {
            XCTAssertTrue(map.neighbors[step.0].contains { $0.node == step.1 },
                          "Leg \(leg.id) leaves the streets", file: file, line: line)
        }
    }
}
