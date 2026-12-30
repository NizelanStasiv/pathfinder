import XCTest
@testable import Pathfinder

@MainActor
final class JourneyViewportTests: XCTestCase {

    private let mapSize = CGSize(width: 402, height: 874)
    private let headline = CGRect(x: 24, y: 60, width: 354, height: 80)
    private let insetMap = CGRect(x: 24, y: 24, width: 354, height: 826)

    private func buttons(minY: CGFloat) -> CGRect {
        CGRect(x: 24, y: minY, width: 354, height: 120)
    }

    func testMeasured_beforeEverythingIsMeasured_returnsNil() {
        let buttons = buttons(minY: 700)

        XCTAssertNil(JourneyViewport.measured(mapSize: .zero, headlineFrame: headline, buttonsFrame: buttons))
        XCTAssertNil(JourneyViewport.measured(
            mapSize: CGSize(width: 402, height: 0), headlineFrame: headline, buttonsFrame: buttons
        ))
        XCTAssertNil(JourneyViewport.measured(mapSize: mapSize, headlineFrame: .zero, buttonsFrame: buttons))
        XCTAssertNil(JourneyViewport.measured(mapSize: mapSize, headlineFrame: headline, buttonsFrame: .zero))
    }

    func testMeasured_withRoomBetweenContent_usesTheBandWithMargins() {
        let viewport = JourneyViewport.measured(
            mapSize: mapSize, headlineFrame: headline, buttonsFrame: buttons(minY: 700)
        )

        XCTAssertEqual(viewport, JourneyViewport(
            size: mapSize, routableArea: CGRect(x: 24, y: 164, width: 354, height: 512)
        ))
    }

    func testMeasured_atMinimumBandHeight_keepsTheBand() {
        // Top is 164, so buttons at 288 leave exactly 100 points.
        let viewport = JourneyViewport.measured(
            mapSize: mapSize, headlineFrame: headline, buttonsFrame: buttons(minY: 288)
        )

        XCTAssertEqual(JourneyViewport.minimumBandHeight, 100)
        XCTAssertEqual(viewport?.routableArea, CGRect(x: 24, y: 164, width: 354, height: 100))
    }

    func testMeasured_belowMinimumBandHeight_usesTheWholeInsetMap() {
        let viewport = JourneyViewport.measured(
            mapSize: mapSize, headlineFrame: headline, buttonsFrame: buttons(minY: 287.5)
        )

        XCTAssertEqual(viewport, JourneyViewport(size: mapSize, routableArea: insetMap))
    }

    func testMeasured_withOverlappingFrames_usesTheWholeInsetMap() {
        for minY: CGFloat in [-200, 0, 60, 100, 140] {
            let viewport = JourneyViewport.measured(
                mapSize: mapSize, headlineFrame: headline, buttonsFrame: buttons(minY: minY)
            )

            XCTAssertEqual(viewport?.routableArea, insetMap, "buttons at \(minY)")
        }
    }

    func testMeasured_inFallback_doesNotDependOnScrollOffset() {
        let viewports = stride(from: CGFloat(-600), through: 300, by: 37).map { offset in
            JourneyViewport.measured(
                mapSize: mapSize,
                headlineFrame: headline.offsetBy(dx: 0, dy: offset),
                buttonsFrame: buttons(minY: 200).offsetBy(dx: 0, dy: offset)
            )
        }

        XCTAssertTrue(viewports.allSatisfy { $0 == JourneyViewport(size: mapSize, routableArea: insetMap) })
    }
}
