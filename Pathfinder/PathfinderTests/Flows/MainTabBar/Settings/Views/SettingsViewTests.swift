import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class SettingsViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testDarkModeSwitch_isShownAndWritesTheChoice() async throws {
        let appearance = AppearanceSettings()
        let hosted = try HostedView(
            SettingsView(viewModel: SettingsViewModel(appearance: appearance))
                .environment(\.colorScheme, .light)
        )
        self.hosted = hosted
        let shown = await hosted.waitUntil {
            hosted.switches.count == 1 && hosted.recognizedText().contains("Dark mode")
        }
        XCTAssertTrue(shown, hosted.recognizedText())
        let toggle = try XCTUnwrap(hosted.switches.first)
        XCTAssertTrue(toggle.isEnabled)
        XCTAssertFalse(toggle.isOn)
        XCTAssertNil(appearance.isDarkModeEnabled)

        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)

        let chosen = await hosted.waitUntil { appearance.isDarkModeEnabled == true }
        XCTAssertTrue(chosen)
    }
}
