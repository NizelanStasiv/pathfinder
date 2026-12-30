import XCTest
@testable import Pathfinder

@MainActor
final class MapViewportTransformTests: XCTestCase {

    private let mapSize = CGSize(width: 1200, height: 1200)

    func testInit_withPortraitView_fillsHeightAndCropsSides() throws {
        let transform = try XCTUnwrap(MapViewportTransform(
            mapSize: mapSize, viewSize: CGSize(width: 600, height: 1800)
        ))

        XCTAssertEqual(transform.scale, 1.5)
        XCTAssertEqual(transform.offset, CGPoint(x: -600, y: 0))
    }

    func testInit_withLandscapeView_fillsWidthAndCropsTopAndBottom() throws {
        let transform = try XCTUnwrap(MapViewportTransform(
            mapSize: mapSize, viewSize: CGSize(width: 1800, height: 600)
        ))

        XCTAssertEqual(transform.scale, 1.5)
        XCTAssertEqual(transform.offset, CGPoint(x: 0, y: -600))
    }

    func testInit_withSquareView_scalesWithoutCropping() throws {
        let transform = try XCTUnwrap(MapViewportTransform(
            mapSize: mapSize, viewSize: CGSize(width: 600, height: 600)
        ))

        XCTAssertEqual(transform.scale, 0.5)
        XCTAssertEqual(transform.offset, .zero)
    }

    func testViewPoint_ofMapCenter_isViewCenter() throws {
        for size in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 500, height: 500)] {
            let transform = try XCTUnwrap(MapViewportTransform(mapSize: mapSize, viewSize: size))

            let center = transform.viewPoint(CGPoint(x: 600, y: 600))

            XCTAssertEqual(center.x, size.width / 2, accuracy: 0.0001)
            XCTAssertEqual(center.y, size.height / 2, accuracy: 0.0001)
        }
    }

    func testMapRect_isInverseOfViewPoint() throws {
        let rect = CGRect(x: 24, y: 180, width: 354, height: 500)
        for size in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402)] {
            let transform = try XCTUnwrap(MapViewportTransform(mapSize: mapSize, viewSize: size))

            let mapRect = transform.mapRect(rect)
            let origin = transform.viewPoint(mapRect.origin)
            let corner = transform.viewPoint(CGPoint(x: mapRect.maxX, y: mapRect.maxY))

            XCTAssertEqual(origin.x, rect.minX, accuracy: 0.0001)
            XCTAssertEqual(origin.y, rect.minY, accuracy: 0.0001)
            XCTAssertEqual(corner.x, rect.maxX, accuracy: 0.0001)
            XCTAssertEqual(corner.y, rect.maxY, accuracy: 0.0001)
        }
    }

    func testInit_withEmptyOrNegativeSize_returnsNil() {
        let valid = CGSize(width: 100, height: 100)
        for empty in [CGSize.zero, CGSize(width: 0, height: 100), CGSize(width: 100, height: 0),
                      CGSize(width: -100, height: 100), CGSize(width: 100, height: -100)] {
            // CGSize keeps negative values, so these must be rejected too.
            XCTAssertNil(MapViewportTransform(mapSize: valid, viewSize: empty), "view \(empty)")
            XCTAssertNil(MapViewportTransform(mapSize: empty, viewSize: valid), "map \(empty)")
        }
    }
}
