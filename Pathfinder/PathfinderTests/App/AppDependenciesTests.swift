import FirebaseCore
import XCTest
@testable import Pathfinder

/// Only the inert paths are run: the live path configures the production project.
@MainActor
final class AppDependenciesTests: XCTestCase {

    func testMake_underXCTestConfiguration_isInert() {
        let dependencies = AppDependencies.make(environment: ["XCTestConfigurationFilePath": "/tmp/x"])

        XCTAssertTrue(dependencies.authenticationService is InertAuthenticationService)
    }

    func testMake_inPreviews_isInert() {
        let dependencies = AppDependencies.make(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "1"])

        XCTAssertTrue(dependencies.authenticationService is InertAuthenticationService)
    }

    /// UI tests rely on this argument to stay away from the production project.
    func testMake_withInertServicesArgument_isInert() {
        let dependencies = AppDependencies.make(environment: [:], arguments: ["Pathfinder", "-useInertServices"])

        XCTAssertTrue(dependencies.authenticationService is InertAuthenticationService)
        XCTAssertTrue(dependencies.routeProvider is InertRouteProvider)
        XCTAssertTrue(dependencies.offlineMapProvider is InertOfflineMapProvider)
        XCTAssertTrue(dependencies.locationProvider is InertLocationProvider)
        XCTAssertNil(FirebaseApp.app())
    }

    func testTestHost_neverConfiguredFirebase() throws {
        // Without this variable the host app would have gone live at launch.
        _ = try XCTUnwrap(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"])

        XCTAssertNil(FirebaseApp.app())
        XCTAssertTrue(AppDependencies.make().authenticationService is InertAuthenticationService)
    }

    func testInertService_isSignedOutAndRejectsSignIn() async {
        let service = InertAuthenticationService()

        XCTAssertNil(service.currentUser)
        XCTAssertNoThrow(try service.signOut())
        do {
            try await service.deleteAccount()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? AuthenticationError, .notConfigured)
        }
        XCTAssertFalse(service.handle(URL(string: "pathfinder://anything")!))
        do {
            _ = try await service.signIn(with: .google)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? AuthenticationError, .notConfigured)
        }
    }

    func testMake_inTests_makesEveryMainScreenServiceInert() {
        let dependencies = AppDependencies.make(environment: ["XCTestConfigurationFilePath": "/tmp/x"])

        XCTAssertTrue(dependencies.routeProvider is InertRouteProvider)
        XCTAssertTrue(dependencies.offlineMapProvider is InertOfflineMapProvider)
        XCTAssertTrue(dependencies.locationProvider is InertLocationProvider)
        XCTAssertTrue(dependencies.transitDirectionsOpener is InertTransitDirectionsOpener)
        XCTAssertEqual(dependencies.mapRendering, .placeholder)
        XCTAssertTrue(dependencies.downloadKeepAlive is InertDownloadKeepAlive)
        XCTAssertTrue(dependencies.routeHistoryStore is InertRouteHistoryStore)
        XCTAssertNil(dependencies.appearanceSettings.isDarkModeEnabled)
    }

    func testMake_sampleHistory_needsInertServicesAndStaysAwayFromFirebase() {
        let sample = AppDependencies.make(environment: [:], arguments: ["-useInertServices", "-useSampleHistory"])
        let withoutInert = AppDependencies.make(
            environment: ["XCTestConfigurationFilePath": "/tmp/x"],
            arguments: ["-useSampleHistory"]
        )

        XCTAssertTrue(sample.authenticationService is SampleAuthenticationService)
        XCTAssertTrue(sample.routeHistoryStore is SampleRouteHistoryStore)
        XCTAssertTrue(sample.routeProvider is InertRouteProvider)
        XCTAssertEqual(sample.mapRendering, .placeholder)
        XCTAssertTrue(withoutInert.routeHistoryStore is InertRouteHistoryStore)
        XCTAssertNil(FirebaseApp.app())
    }

    func testMake_undecidedHistory_fakesLocationAndRouteAndLeavesSavingUnchosen() {
        let sample = AppDependencies.make(
            environment: [:],
            arguments: ["-useInertServices", "-useSampleHistory", "-undecidedHistory"]
        )

        XCTAssertTrue(sample.routeProvider is SampleRouteProvider)
        XCTAssertTrue(sample.locationProvider is SampleLocationProvider)
        XCTAssertFalse(sample.routeHistoryStore.hasChosenSaving(for: "any"))
        XCTAssertFalse(sample.routeHistoryStore.isSavingEnabled(for: "any"))
        XCTAssertNil(FirebaseApp.app())
    }

    func testMainScreenServices_forwardsDependencies() {
        let route = FakeRouteProvider()
        let offline = FakeOfflineMapProvider()
        let location = FakeLocationProvider()
        let opener = FakeTransitOpener()
        let keepAlive = FakeDownloadKeepAlive()
        let history = FakeRouteHistoryStore()
        let preferences = RouteHistoryPreferences()
        let services = AppDependencies(
            authenticationService: InertAuthenticationService(),
            routeProvider: route,
            offlineMapProvider: offline,
            locationProvider: location,
            transitDirectionsOpener: opener,
            mapRendering: .mapbox,
            downloadKeepAlive: keepAlive,
            routeHistoryStore: history,
            routeHistoryPreferences: preferences
        ).mainScreenServices

        XCTAssertTrue(services.routeProvider as AnyObject === route)
        XCTAssertTrue(services.offlineMapProvider as AnyObject === offline)
        XCTAssertTrue(services.locationProvider as AnyObject === location)
        XCTAssertTrue(services.transitDirectionsOpener as AnyObject === opener)
        XCTAssertEqual(services.mapRendering, .mapbox)
        XCTAssertTrue(services.downloadKeepAlive as AnyObject === keepAlive)
        XCTAssertTrue(services.routeHistoryStore as AnyObject === history)
        XCTAssertTrue(services.routeHistoryPreferences === preferences)
    }

    func testInertMainScreenServices_doNothingAndFailSafely() async throws {
        let services = MainScreenServices()
        XCTAssertEqual(services.mapRendering, .placeholder)
        XCTAssertTrue(services.routeHistoryStore is InertRouteHistoryStore)

        var snapshots: [LocationSnapshot] = []
        for await snapshot in services.locationProvider.updates() { snapshots.append(snapshot) }
        XCTAssertEqual(snapshots, [LocationSnapshot()])
        let regions = try await services.offlineMapProvider.regions()
        XCTAssertEqual(regions, [])
        do {
            _ = try await services.routeProvider.route(from: .home, to: .work, mode: .walking)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? RouteError, .notConfigured)
        }
        do {
            for try await _ in services.offlineMapProvider.download(name: "a", bounds: .box()) {}
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? OfflineMapError, .unknown)
        }
    }
}
