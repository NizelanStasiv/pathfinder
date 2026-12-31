import CryptoKit
import FirebaseCore
import FirebaseFirestore
import XCTest
@testable import Pathfinder

/// The choices kept on the device. The store gets a Firestore of a made-up
/// project, which these tests never read from or write to.
@MainActor
final class RouteHistoryPreferenceTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "RouteHistoryPreferenceTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeStore() throws -> FirestoreRouteHistoryStore {
        // A named app, so the default one stays unconfigured.
        let name = "offline-unit-tests"
        if FirebaseApp.app(name: name) == nil {
            let options = FirebaseOptions(googleAppID: "1:1:ios:1", gcmSenderID: "1")
            options.projectID = "demo-unit-tests"
            options.apiKey = "A" + String(repeating: "0", count: 38)
            FirebaseApp.configure(name: name, options: options)
        }
        let app = try XCTUnwrap(FirebaseApp.app(name: name))
        return FirestoreRouteHistoryStore(
            database: Firestore.firestore(app: app), defaults: defaults, gate: RouteHistoryWriteGate()
        )
    }

    func testPreferenceKey_isTheHashUnderANewNameAndSeparatePerUser() {
        let uid = "uid-SECRET-123"
        let hash = SHA256.hash(data: Data(uid.utf8)).map { String(format: "%02x", $0) }.joined()

        let key = FirestoreRouteHistoryStore.preferenceKey(for: uid)

        XCTAssertEqual(key, "routeHistory.isCloudSavingEnabled.\(hash)")
        XCTAssertFalse(key.contains(uid))
        XCTAssertNotEqual(key, FirestoreRouteHistoryStore.preferenceKey(for: "uid-other"))
    }

    func testSaving_isOffByDefaultKeptPerUserAndCleared() throws {
        let store = try makeStore()
        XCTAssertFalse(store.isSavingEnabled(for: "a"))
        // The consent for the former on-device store does not carry over.
        let oldKey = FirestoreRouteHistoryStore.preferenceKey(for: "a")
            .replacingOccurrences(of: "isCloudSavingEnabled", with: "isSavingEnabled")
        defaults.set(true, forKey: oldKey)
        XCTAssertFalse(store.isSavingEnabled(for: "a"))

        store.setSavingEnabled(true, for: "a")
        XCTAssertTrue(store.isSavingEnabled(for: "a"))
        XCTAssertFalse(store.isSavingEnabled(for: "b"))
        XCTAssertTrue(try makeStore().isSavingEnabled(for: "a"))

        store.clearPreference(for: "a")
        XCTAssertFalse(store.isSavingEnabled(for: "a"))
        XCTAssertNil(defaults.object(forKey: FirestoreRouteHistoryStore.preferenceKey(for: "a")))
    }

    func testChoice_isUndecidedUntilTurnedOnOrOffAndAgainAfterClearing() throws {
        let store = try makeStore()
        XCTAssertFalse(store.hasChosenSaving(for: "a"))

        store.setSavingEnabled(true, for: "a")
        XCTAssertTrue(store.hasChosenSaving(for: "a"))
        XCTAssertFalse(store.hasChosenSaving(for: "b"))

        store.setSavingEnabled(false, for: "a")
        XCTAssertTrue(store.hasChosenSaving(for: "a"))
        XCTAssertFalse(store.isSavingEnabled(for: "a"))
        XCTAssertTrue(try makeStore().hasChosenSaving(for: "a"))

        store.clearPreference(for: "a")
        XCTAssertFalse(store.hasChosenSaving(for: "a"))
    }

    func testSavingActivations_countOnlyChangesToOnAndAreSharedByCopies() throws {
        let store = try makeStore()
        let copy = store
        XCTAssertEqual(store.savingActivations(for: "a"), 0)

        store.setSavingEnabled(true, for: "a")
        store.setSavingEnabled(true, for: "a")
        XCTAssertEqual(copy.savingActivations(for: "a"), 1)
        store.setSavingEnabled(false, for: "a")
        XCTAssertEqual(store.savingActivations(for: "a"), 1)
        copy.setSavingEnabled(true, for: "a")

        XCTAssertEqual(store.savingActivations(for: "a"), 2)
        XCTAssertEqual(store.savingActivations(for: "b"), 0)
    }

    func testDeleteConfirmationChoice_isOffByDefaultAndPersists() {
        let preferences = RouteHistoryPreferences(defaults: defaults)
        XCTAssertFalse(preferences.skipsDeleteConfirmation)

        preferences.skipsDeleteConfirmation = true

        XCTAssertTrue(RouteHistoryPreferences(defaults: defaults).skipsDeleteConfirmation)
        XCTAssertFalse(RouteHistoryPreferences().skipsDeleteConfirmation)
    }
}
