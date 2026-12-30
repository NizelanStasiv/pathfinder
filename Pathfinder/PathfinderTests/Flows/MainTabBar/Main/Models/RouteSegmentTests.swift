import XCTest
@testable import Pathfinder

@MainActor
final class RouteSegmentTests: XCTestCase {

    private func leg(_ kind: TransitLeg.Kind, _ geometry: [GeoPoint]) -> TransitLeg {
        TransitLeg(
            kind: kind, lineName: nil, headsign: nil, fromName: nil, toName: nil,
            departure: .distantPast, arrival: .distantPast, duration: 0,
            isRealTime: false, geometry: geometry
        )
    }

    private func route(_ mode: TravelMode, geometry: [GeoPoint], legs: [TransitLeg] = []) -> TravelRoute {
        TravelRoute(mode: mode, geometry: geometry, duration: 1, distance: nil, legs: legs)
    }

    func testTransit_skipsShortLegsKeepsPositionsAndStyles() {
        let line = [GeoPoint.home, .work]
        let route = route(.transit, geometry: line, legs: [
            leg(.walk, line),
            leg(.bus, []),
            leg(.tram, [.home]),
            leg(.trolleybus, line),
            leg(.walk, line)
        ])

        XCTAssertEqual(RouteSegment.segments(of: route), [
            RouteSegment(id: 0, style: .walk, points: line),
            RouteSegment(id: 3, style: .solid, points: line),
            RouteSegment(id: 4, style: .walk, points: line)
        ])
    }

    func testTransit_withoutLegLines_drawsNothing() {
        XCTAssertEqual(RouteSegment.segments(of: route(.transit, geometry: [.home, .work])), [])
    }

    func testWalkingAndDriving_areOneSolidLine() {
        for mode in [TravelMode.walking, .driving] {
            XCTAssertEqual(
                RouteSegment.segments(of: route(mode, geometry: [.home, .work])),
                [RouteSegment(id: 0, style: .solid, points: [.home, .work])]
            )
            XCTAssertEqual(RouteSegment.segments(of: route(mode, geometry: [.home])), [])
            XCTAssertEqual(RouteSegment.segments(of: route(mode, geometry: [])), [])
        }
    }
}
