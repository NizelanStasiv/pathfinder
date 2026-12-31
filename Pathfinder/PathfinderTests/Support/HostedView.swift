import SwiftUI
import UIKit
import Vision
import XCTest

/// Hosts a SwiftUI view in a real window so tests can inspect the UIKit
/// containers that SwiftUI creates for `NavigationStack` and `TabView`.
@MainActor
final class HostedView {
    private let window: UIWindow

    init<Content: View>(_ view: Content) throws {
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "The test host has no window scene"
        )
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
    }

    func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
    }

    var tabBarController: UITabBarController? {
        controllers(from: window.rootViewController).lazy.compactMap { $0 as? UITabBarController }.first
    }

    /// The UIKit switches behind SwiftUI toggles.
    var switches: [UISwitch] {
        func switches(in view: UIView) -> [UISwitch] {
            ((view as? UISwitch).map { [$0] } ?? []) + view.subviews.flatMap(switches)
        }
        return switches(in: window)
    }

    /// Visible and content heights of the scroll views on screen.
    var scrollViewHeights: [(visible: CGFloat, content: CGFloat)] {
        func scrollViews(in view: UIView) -> [UIScrollView] {
            ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        return scrollViews(in: window).map { ($0.bounds.height, $0.contentSize.height) }
    }

    /// Names of the custom actions of each accessibility element. SwiftUI only
    /// builds these elements while accessibility is in use.
    var accessibilityActionNames: [[String]] {
        func actions(of object: NSObject) -> [[String]] {
            let own = (object.accessibilityCustomActions ?? []).map(\.name)
            var children = object.accessibilityElements as? [NSObject] ?? []
            if children.isEmpty {
                children = (object as? UIView)?.subviews ?? []
            }
            return (own.isEmpty ? [] : [own]) + children.flatMap(actions)
        }
        return actions(of: window)
    }

    /// The style the hosting controller resolved, after `preferredColorScheme`.
    var interfaceStyle: UIUserInterfaceStyle? {
        window.rootViewController?.traitCollection.userInterfaceStyle
    }

    /// Class names of every UIKit view in the window.
    var viewClassNames: [String] {
        func names(of view: UIView) -> [String] {
            [NSStringFromClass(type(of: view))] + view.subviews.flatMap(names)
        }
        return names(of: window)
    }

    /// Titles of the navigation screens that are currently on screen.
    var visibleNavigationTitles: [String] {
        controllers(from: window.rootViewController)
            .compactMap { $0 as? UINavigationController }
            .filter { $0.viewIfLoaded?.window != nil }
            .compactMap { $0.topViewController?.navigationItem.title }
    }

    /// Share of pixels in the bottom part of the screen whose color lies on the
    /// gradient between the two given colors.
    /// SwiftUI draws buttons without UIKit views, and unit tests have no
    /// accessibility tree, so the rendered pixels are inspected.
    func bottomCoverage(from start: UIColor, to end: UIColor, height fraction: CGFloat = 0.3) -> Double {
        let first = rgb(of: start)
        let delta = zip(rgb(of: end), first).map { $0 - $1 }
        let squaredLength = delta.reduce(0) { $0 + $1 * $1 }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let width = Int(window.bounds.width)
        let height = Int(window.bounds.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let cgImage = image.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: &pixels, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return 0 }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // The bitmap rows run from top to bottom.
        let firstRow = Int(CGFloat(height) * (1 - fraction))
        var matches = 0
        for offset in stride(from: firstRow * width * 4, to: pixels.count, by: 4) {
            let pixel = (0..<3).map { CGFloat(pixels[offset + $0]) / 255 }
            // The nearest point of the gradient to this pixel.
            let projection = (0..<3).reduce(0) { $0 + (pixel[$1] - first[$1]) * delta[$1] }
            let t = squaredLength > 0 ? min(max(projection / squaredLength, 0), 1) : 0
            if (0..<3).allSatisfy({ abs(pixel[$0] - first[$0] - t * delta[$0]) < 0.06 }) {
                matches += 1
            }
        }
        return Double(matches) / Double((height - firstRow) * width)
    }

    /// Text read from the rendered screen. It tells screens apart when they
    /// use the same controls and colors.
    func recognizedText() -> String {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let cgImage = image.cgImage else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
        } catch {
            return "Text recognition failed: \(error)"
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// The window as it looks now, for attaching to a test report.
    func screenshot() -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    /// Returns `false` when nothing on screen can scroll down.
    @discardableResult
    func scrollToBottom() -> Bool {
        func scrollViews(in view: UIView) -> [UIScrollView] {
            ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        guard let scroll = scrollViews(in: window).first else { return false }
        let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        guard bottom > scroll.contentOffset.y else { return false }
        scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        return true
    }

    /// Back to the start of the first scroll view, such as after its content shrank.
    func scrollToTop() {
        func scrollViews(in view: UIView) -> [UIScrollView] {
            ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        guard let scroll = scrollViews(in: window).first else { return }
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: false)
    }

    private func rgb(of color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue]
    }

    /// Polls until the condition holds. Returns `false` on timeout.
    func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            if Date() > deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    private func controllers(from root: UIViewController?) -> [UIViewController] {
        guard let root else { return [] }
        return [root] + root.children.flatMap { controllers(from: $0) }
    }
}
