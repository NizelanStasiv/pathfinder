import SwiftUI
import UIKit
import XCTest
@testable import Pathfinder

@MainActor
final class LaunchScreenTests: XCTestCase {

    func testAppBundle_declaresOnlyTheLaunchStoryboard() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String, "LaunchScreen")
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen"))
    }

    func testStoryboard_showsOnboardingMapFullBleed() throws {
        let view = try launchView()
        let imageViews = view.subviews.compactMap { $0 as? UIImageView }
        XCTAssertEqual(imageViews.count, 1)
        let imageView = try XCTUnwrap(imageViews.first)

        XCTAssertNotNil(imageView.image)
        XCTAssertEqual(imageView.contentMode, .scaleAspectFill)
        XCTAssertTrue(imageView.clipsToBounds)

        // Edges must be tied to the superview, not to the safe area guide.
        for edge in [NSLayoutConstraint.Attribute.top, .bottom, .leading, .trailing] {
            let pinned = view.constraints.contains { constraint in
                let items = [constraint.firstItem, constraint.secondItem]
                return constraint.firstAttribute == edge && constraint.secondAttribute == edge
                    && constraint.constant == 0 && constraint.multiplier == 1
                    && items.contains { $0 === view } && items.contains { $0 === imageView }
            }
            XCTAssertTrue(pinned, "Edge \(edge.rawValue) is not pinned to the superview")
        }

        for size in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402)] {
            view.frame = CGRect(origin: .zero, size: size)
            view.layoutIfNeeded()
            XCTAssertEqual(imageView.frame, view.bounds)
        }
    }

    func testStoryboardBackground_matchesOnboardingLandColor() throws {
        let background = try XCTUnwrap(launchView().backgroundColor)
        let expected = components(of: UIColor(OnboardingPalette.land))

        for (actual, expected) in zip(components(of: background), expected) {
            XCTAssertEqual(actual, expected, accuracy: 0.005)
        }
    }

    func testMapAsset_hasTheShapeOfTheStreetMap() throws {
        let image = try XCTUnwrap(UIImage(named: "OnboardingMap"))

        XCTAssertEqual(image.size.width, image.size.height)
        XCTAssertEqual(StreetMap.city.size.width, StreetMap.city.size.height)
    }

    /// iOS shows a black launch screen when a launch image decodes to more
    /// than 25 000 000 bytes.
    func testMapAsset_decodedSize_staysWithinLaunchScreenLimit() throws {
        let image = try XCTUnwrap(UIImage(named: "OnboardingMap")?.cgImage)

        XCTAssertLessThanOrEqual(image.width * image.height * 4, 25_000_000)
        XCTAssertLessThanOrEqual(image.bytesPerRow * image.height, 25_000_000)
    }

    private func launchView() throws -> UIView {
        let storyboard = UIStoryboard(name: "LaunchScreen", bundle: .main)
        let controller = try XCTUnwrap(storyboard.instantiateInitialViewController())
        return try XCTUnwrap(controller.view)
    }

    private func components(of color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }
}
