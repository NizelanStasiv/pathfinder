import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class SettingsViewModelTests: XCTestCase {

    func testInit_withoutArgument_usesDefaultTitle() {
        let viewModel = SettingsViewModel()

        XCTAssertEqual(viewModel.title, "Settings")
        XCTAssertEqual(viewModel.model, SettingsModel(title: "Settings"))
    }

    func testInit_withModel_exposesInjectedModelAndTitle() {
        let model = SettingsModel(title: "Injected title")

        let viewModel = SettingsViewModel(model: model)

        XCTAssertEqual(viewModel.model, model)
        XCTAssertEqual(viewModel.title, "Injected title")
    }

    func testTitle_withEmptyModelTitle_isEmpty() {
        let viewModel = SettingsViewModel(model: SettingsModel(title: ""))

        XCTAssertEqual(viewModel.title, "")
    }
}

@MainActor
final class SettingsViewModelAppearanceTests: XCTestCase {

    func testUntilChosen_switchShowsTheSystemScheme() {
        let appearance = AppearanceSettings()
        let viewModel = SettingsViewModel(appearance: appearance)

        XCTAssertTrue(viewModel.isDarkMode(current: .dark))
        XCTAssertFalse(viewModel.isDarkMode(current: .light))
        XCTAssertNil(appearance.isDarkModeEnabled, "Reading must not choose")
    }

    func testChoice_winsOverTheSystemScheme() {
        let appearance = AppearanceSettings()
        let viewModel = SettingsViewModel(appearance: appearance)

        viewModel.setDarkMode(true)
        XCTAssertTrue(viewModel.isDarkMode(current: .light))
        XCTAssertEqual(appearance.preferredColorScheme, .dark)

        viewModel.setDarkMode(false)
        XCTAssertFalse(viewModel.isDarkMode(current: .dark))
        XCTAssertEqual(appearance.preferredColorScheme, .light)
    }
}
