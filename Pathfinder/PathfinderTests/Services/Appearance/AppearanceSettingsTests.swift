import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class AppearanceSettingsTests: XCTestCase {

    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "AppearanceSettingsTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private var stored: [String: Any] {
        defaults.persistentDomain(forName: suite) ?? [:]
    }

    func testUntouched_followsSystemAndWritesNothing() {
        let settings = AppearanceSettings(defaults: defaults)

        XCTAssertNil(settings.isDarkModeEnabled)
        XCTAssertNil(settings.preferredColorScheme)
        XCTAssertTrue(stored.isEmpty, "\(stored)")
    }

    func testChoice_persistsIntoANewInstance() {
        for (isDark, scheme) in [(true, ColorScheme.dark), (false, .light)] {
            AppearanceSettings(defaults: defaults).setDarkMode(isDark)

            let restored = AppearanceSettings(defaults: defaults)

            XCTAssertEqual(restored.isDarkModeEnabled, isDark)
            XCTAssertEqual(restored.preferredColorScheme, scheme)
        }
    }

    func testWithoutDefaults_choiceStaysInMemory() {
        let key = "appearance.isDarkModeEnabled"
        let before = UserDefaults.standard.object(forKey: key) as? Bool
        let settings = AppearanceSettings()

        settings.setDarkMode(before != true)

        XCTAssertEqual(settings.isDarkModeEnabled, before != true)
        XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? Bool, before)
        XCTAssertNil(AppearanceSettings().isDarkModeEnabled)
    }
}
