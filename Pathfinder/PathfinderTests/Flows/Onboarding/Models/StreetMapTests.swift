import XCTest
@testable import Pathfinder

@MainActor
final class StreetMapTests: XCTestCase {

    func testInit_withSegment_makesNeighborsSymmetricWithEuclideanLength() {
        let map = StreetMapFixtures.map(nodes: [.zero, CGPoint(x: 3, y: 4)], edges: [(0, 1)])

        XCTAssertEqual(map.neighbors[0].map(\.node), [1])
        XCTAssertEqual(map.neighbors[1].map(\.node), [0])
        XCTAssertEqual(map.neighbors[0][0].length, 5)
        XCTAssertEqual(map.neighbors[1][0].length, 5)
    }

    func testInit_withInvalidSegmentsAndWaypoints_ignoresThem() {
        let map = StreetMapFixtures.map(
            nodes: [.zero, CGPoint(x: 10, y: 0)],
            edges: [(-1, 0), (0, 2), (7, 9), (1, 1), (0, 1)],
            waypoints: [-1, 0, 1, 2]
        )

        XCTAssertEqual(map.segments.count, 1)
        XCTAssertEqual(map.neighbors.map(\.count), [1, 1])
        XCTAssertEqual(map.waypoints, [0, 1])
    }

    func testCity_neighbors_areSymmetricAndMatchSegments() {
        let city = StreetMap.city

        XCTAssertEqual(city.neighbors.count, city.nodes.count)
        XCTAssertEqual(city.neighbors.reduce(0) { $0 + $1.count }, city.segments.count * 2)
        for (node, neighbors) in city.neighbors.enumerated() {
            for neighbor in neighbors {
                XCTAssertTrue(
                    city.neighbors[neighbor.node].contains { $0.node == node && $0.length == neighbor.length },
                    "\(node) -> \(neighbor.node) has no way back"
                )
            }
        }
    }

    func testCity_waypoints_areValidUniqueAndConnected() {
        let city = StreetMap.city

        XCTAssertFalse(city.waypoints.isEmpty)
        XCTAssertEqual(Set(city.waypoints).count, city.waypoints.count)
        for waypoint in city.waypoints {
            XCTAssertTrue(city.nodes.indices.contains(waypoint))
            XCTAssertFalse(city.neighbors[waypoint].isEmpty, "Waypoint \(waypoint) has no street")
        }
    }

    func testSeededGenerator_producesSplitMix64ReferenceSequence() {
        var generator = SeededRandomNumberGenerator(seed: 0)

        XCTAssertEqual(generator.next(), 0xE220_A839_7B1D_CDAF)
        XCTAssertEqual(generator.next(), 0x6E78_9E6A_A1B9_65F4)
        XCTAssertEqual(generator.next(), 0x06C4_5D18_8009_454F)
    }

    /// The launch image is drawn from this graph. If the city changes,
    /// regenerate the OnboardingMap asset and then update these values.
    func testCity_geometry_matchesTheRecordedFingerprint() {
        let city = StreetMap.city
        let totalLength = city.segments.reduce(CGFloat.zero) {
            $0 + city.nodes[$1.start].distance(to: city.nodes[$1.end])
        }

        XCTAssertEqual(city.size, CGSize(width: 1200, height: 1200))
        XCTAssertEqual(city.nodes.count, 1943)
        XCTAssertEqual(city.segments.count, 2170)
        XCTAssertEqual(city.waypoints.count, 295)
        XCTAssertEqual(totalLength, 46769.28, accuracy: 0.5)
    }
}
