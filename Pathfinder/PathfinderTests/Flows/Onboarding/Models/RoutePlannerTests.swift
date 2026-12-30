import XCTest
@testable import Pathfinder

@MainActor
final class RoutePlannerTests: XCTestCase {

    private let everywhere = CGRect(x: -10, y: -10, width: 2000, height: 2000)

    // MARK: - Shortest route

    func testShortestRoute_withShorterPathOfMoreNodes_choosesShortestLength() throws {
        // 0-1-2-3 is 100 long, 0-4-3 has fewer nodes but is about 224 long.
        let map = StreetMapFixtures.map(
            nodes: [
                CGPoint(x: 0, y: 0), CGPoint(x: 33, y: 0), CGPoint(x: 66, y: 0),
                CGPoint(x: 100, y: 0), CGPoint(x: 50, y: 100),
            ],
            edges: [(0, 4), (4, 3), (0, 1), (1, 2), (2, 3)]
        )

        let route = try XCTUnwrap(RoutePlanner(map: map).shortestRoute(from: 0, to: 3, within: everywhere))

        XCTAssertEqual(route.nodes, [0, 1, 2, 3])
        XCTAssertEqual(route.points, route.nodes.map { map.nodes[$0] })
        XCTAssertEqual(route.length, 100, accuracy: 0.001)
    }

    func testShortestRoute_whenShortcutLeavesArea_takesLongerRouteInside() throws {
        // The direct path runs through node 1, which is outside the area.
        let map = StreetMapFixtures.map(
            nodes: [
                CGPoint(x: 0, y: 100), CGPoint(x: 50, y: 0),
                CGPoint(x: 100, y: 100), CGPoint(x: 50, y: 300),
            ],
            edges: [(0, 1), (1, 2), (0, 3), (3, 2)]
        )
        let area = CGRect(x: -10, y: 50, width: 200, height: 300)

        let route = try XCTUnwrap(RoutePlanner(map: map).shortestRoute(from: 0, to: 2, within: area))

        XCTAssertEqual(route.nodes, [0, 3, 2])
        XCTAssertTrue(route.points.allSatisfy(area.contains))
    }

    func testShortestRoute_toDisconnectedNode_returnsNil() {
        let map = StreetMapFixtures.map(
            nodes: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 90, y: 0)],
            edges: [(0, 1)]
        )

        XCTAssertNil(RoutePlanner(map: map).shortestRoute(from: 0, to: 2, within: everywhere))
    }

    func testShortestRoute_withInvalidIndicesOrOutsideArea_returnsNil() {
        let planner = RoutePlanner(map: StreetMapFixtures.line(count: 3))

        XCTAssertNil(planner.shortestRoute(from: -1, to: 1, within: everywhere))
        XCTAssertNil(planner.shortestRoute(from: 3, to: 1, within: everywhere))
        XCTAssertNil(planner.shortestRoute(from: 0, to: -1, within: everywhere))
        XCTAssertNil(planner.shortestRoute(from: 0, to: 3, within: everywhere))
        XCTAssertNil(planner.shortestRoute(from: 0, to: 2, within: CGRect(x: 105, y: 0, width: 500, height: 500)))
        XCTAssertNil(planner.shortestRoute(from: 0, to: 2, within: CGRect(x: 0, y: 0, width: 115, height: 500)))
        XCTAssertNil(planner.shortestRoute(from: 0, to: 2, within: .null))
    }

    func testShortestRoute_onRandomGraphs_matchesFloydWarshall() {
        var random = SeededRandomNumberGenerator(seed: 7)
        let area = CGRect(x: 0, y: 0, width: 80, height: 101)

        for graph in 0..<30 {
            let count = 10
            let nodes = (0..<count).map { _ in
                CGPoint(x: .random(in: 0...100, using: &random), y: .random(in: 0...100, using: &random))
            }
            var edges: [(Int, Int)] = []
            for a in 0..<count {
                for b in (a + 1)..<count where Int.random(in: 0..<100, using: &random) < 28 {
                    edges.append((a, b))
                }
            }

            var expected = [[CGFloat]](repeating: [CGFloat](repeating: .infinity, count: count), count: count)
            for node in 0..<count where area.contains(nodes[node]) { expected[node][node] = 0 }
            for (a, b) in edges where area.contains(nodes[a]) && area.contains(nodes[b]) {
                expected[a][b] = nodes[a].distance(to: nodes[b])
                expected[b][a] = expected[a][b]
            }
            for k in 0..<count {
                for i in 0..<count {
                    for j in 0..<count {
                        expected[i][j] = min(expected[i][j], expected[i][k] + expected[k][j])
                    }
                }
            }

            let map = StreetMapFixtures.map(nodes: nodes, edges: edges)
            let planner = RoutePlanner(map: map)
            for start in 0..<count {
                for destination in 0..<count {
                    let route = planner.shortestRoute(from: start, to: destination, within: area)
                    let distance = expected[start][destination]
                    let context = "graph \(graph), \(start) -> \(destination)"
                    guard distance < .infinity else {
                        XCTAssertNil(route, context)
                        continue
                    }
                    guard let route else {
                        XCTFail("No route, " + context)
                        continue
                    }
                    XCTAssertEqual(route.length, distance, accuracy: 0.001, context)
                    XCTAssertEqual(route.nodes.first, start, context)
                    XCTAssertEqual(route.nodes.last, destination, context)
                    let walked = zip(route.nodes, route.nodes.dropFirst()).reduce(CGFloat.zero) { total, step in
                        XCTAssertTrue(map.neighbors[step.0].contains { $0.node == step.1 }, context)
                        return total + nodes[step.0].distance(to: nodes[step.1])
                    }
                    XCTAssertEqual(walked, distance, accuracy: 0.001, context)
                }
            }
        }
    }

    // MARK: - Waypoints

    func testWaypoints_excludesOutsideNodesAndNodesWithoutStreetInside() {
        // 0-1 inside; 2 is inside but its only street leads outside to 3;
        // 4 is inside without streets; 5-0 is a street but 5 is no waypoint.
        let map = StreetMapFixtures.map(
            nodes: [
                CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 10), CGPoint(x: 30, y: 10),
                CGPoint(x: 500, y: 10), CGPoint(x: 40, y: 10), CGPoint(x: 10, y: 20),
            ],
            edges: [(0, 1), (2, 3), (5, 0)],
            waypoints: [0, 1, 2, 3, 4]
        )

        let waypoints = RoutePlanner(map: map).waypoints(in: CGRect(x: 0, y: 0, width: 100, height: 100))

        XCTAssertEqual(waypoints, [0, 1])
    }

    func testWaypoints_withEmptyArea_isEmpty() {
        let planner = RoutePlanner(map: StreetMapFixtures.line(count: 3))

        XCTAssertEqual(planner.waypoints(in: .null), [])
        XCTAssertEqual(planner.waypoints(in: .zero), [])
    }

    // MARK: - Random route

    func testRandomRoute_respectsMinimumDistanceAndUsesEveryEligibleDestination() {
        let destinations = destinations(on: StreetMapFixtures.line(count: 8), minimumDistance: 50)

        XCTAssertEqual(destinations, [5, 6, 7])
    }

    func testRandomRoute_withZeroMinimumDistance_neverReturnsStart() {
        let destinations = destinations(on: StreetMapFixtures.line(count: 4), minimumDistance: 0)

        XCTAssertEqual(destinations, [1, 2, 3])
    }

    func testRandomRoute_whenNothingIsFarEnough_usesFarthestHalfRoundedUp() {
        XCTAssertEqual(destinations(on: StreetMapFixtures.line(count: 5), minimumDistance: 1000), [3, 4])
        XCTAssertEqual(destinations(on: StreetMapFixtures.line(count: 6), minimumDistance: 1000), [3, 4, 5])
        XCTAssertEqual(destinations(on: StreetMapFixtures.line(count: 2), minimumDistance: 1000), [1])
    }

    func testRandomRoute_neverChoosesDisconnectedOrNonWaypointNodes() {
        let map = StreetMapFixtures.map(
            nodes: (0..<4).map { CGPoint(x: CGFloat($0) * 10, y: 0) },
            edges: [(0, 1), (1, 2)],
            waypoints: [0, 2, 3]
        )

        XCTAssertEqual(destinations(on: map, minimumDistance: 0), [2])
    }

    func testRandomRoute_returnsShortestRouteInsideArea() throws {
        let map = StreetMapFixtures.map(
            nodes: [
                CGPoint(x: 0, y: 100), CGPoint(x: 50, y: 0),
                CGPoint(x: 100, y: 100), CGPoint(x: 50, y: 300),
            ],
            edges: [(0, 1), (1, 2), (0, 3), (3, 2)],
            waypoints: [0, 2]
        )
        var random = SeededRandomNumberGenerator(seed: 1)

        let route = try XCTUnwrap(RoutePlanner(map: map).randomRoute(
            from: 0, within: CGRect(x: -10, y: 50, width: 200, height: 300),
            minimumDistance: 0, using: &random
        ))

        XCTAssertEqual(route.nodes, [0, 3, 2])
    }

    func testRandomRoute_withoutCandidates_returnsNil() {
        let map = StreetMapFixtures.map(nodes: [.zero, CGPoint(x: 10, y: 0)], edges: [])
        var random = SeededRandomNumberGenerator(seed: 1)

        XCTAssertNil(RoutePlanner(map: map).randomRoute(
            from: 0, within: everywhere, minimumDistance: 0, using: &random
        ))
    }

    func testRandomRoute_withInvalidStartOrEmptyArea_returnsNil() {
        let planner = RoutePlanner(map: StreetMapFixtures.line(count: 3))
        var random = SeededRandomNumberGenerator(seed: 1)

        for start in [-1, 3] {
            XCTAssertNil(planner.randomRoute(from: start, within: everywhere, minimumDistance: 0, using: &random))
        }
        for area in [CGRect.null, .zero, CGRect(x: 105, y: 0, width: 500, height: 500)] {
            XCTAssertNil(planner.randomRoute(from: 0, within: area, minimumDistance: 0, using: &random))
        }
    }

    private func destinations(on map: StreetMap, minimumDistance: CGFloat) -> Set<Int> {
        let planner = RoutePlanner(map: map)
        var random = SeededRandomNumberGenerator(seed: 11)
        return Set((0..<200).compactMap { _ in
            planner.randomRoute(
                from: 0, within: everywhere, minimumDistance: minimumDistance, using: &random
            )?.nodes.last
        })
    }
}
