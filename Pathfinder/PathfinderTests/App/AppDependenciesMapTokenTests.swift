import FirebaseCore
import XCTest
@testable import Pathfinder

/// Only the inert paths are run. `-useMapboxMap` is left out, because it applies
/// the token cached on this device to the Mapbox SDK.
@MainActor
final class AppDependenciesMapTokenTests: XCTestCase {

    func testMake_inertPaths_useInertTokensAndLeaveFirebaseUnconfigured() {
        let inert = [
            AppDependencies.make(environment: ["XCTestConfigurationFilePath": "/tmp/x"], arguments: []),
            AppDependencies.make(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "1"], arguments: []),
            AppDependencies.make(environment: [:], arguments: ["-useInertServices"]),
            AppDependencies.make(environment: [:], arguments: ["-useInertServices", "-useSampleHistory"])
        ]

        for dependencies in inert {
            XCTAssertTrue(dependencies.mapboxTokens is InertMapboxTokenProvider)
            XCTAssertTrue(dependencies.mainScreenServices.mapboxTokens is InertMapboxTokenProvider)
        }
        XCTAssertNil(FirebaseApp.app())
    }

    func testMainScreenServices_forwardsTheTokenProvider() {
        let tokens = FixedMapboxTokens("pk.a")
        var dependencies = AppDependencies.make(environment: [:], arguments: ["-useInertServices"])
        dependencies.mapboxTokens = tokens

        XCTAssertTrue(dependencies.mainScreenServices.mapboxTokens === tokens)
    }

    func testDefaults_areInert() {
        XCTAssertTrue(MainScreenServices().mapboxTokens is InertMapboxTokenProvider)
    }

    /// The token comes from the server, so the app bundle must not carry one.
    func testInfoPlist_hasNoMapboxToken() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken"))
    }
}
