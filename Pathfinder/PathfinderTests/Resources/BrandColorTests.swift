import UIKit
import XCTest
@testable import Pathfinder

@MainActor
final class BrandColorTests: XCTestCase {

    private let dark = [0x0A, 0x63, 0x00]
    private let light = [0x27, 0xC5, 0x00]

    func testBrandAssets_resolveToTheBrandHexValues() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            try assertColor("BrandDark", in: style, equals: dark)
            try assertColor("BrandLight", in: style, equals: light)
        }
        try assertColor("AccentColor", in: .light, equals: dark)
        try assertColor("AccentColor", in: .dark, equals: light)
    }

    private func assertColor(
        _ name: String,
        in style: UIUserInterfaceStyle,
        equals expected: [Int],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let color = try XCTUnwrap(UIColor(named: name), file: file, line: line)
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), file: file, line: line)

        XCTAssertEqual(
            [red, green, blue].map { Int(($0 * 255).rounded()) }, expected,
            "\(name), style \(style.rawValue)", file: file, line: line
        )
        XCTAssertEqual(alpha, 1, file: file, line: line)
    }
}
