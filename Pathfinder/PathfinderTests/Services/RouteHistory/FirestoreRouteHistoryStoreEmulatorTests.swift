import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import XCTest
@testable import Pathfinder

/// Firestore has a `GeoPoint` of its own.
private typealias Point = Pathfinder.GeoPoint

/// The production history and user stores against the local Auth and Firestore
/// emulators, with `firestore.rules` enforced. Skipped when they are not running.
/// Only named apps of a made-up demo project are used, never the default app.
///
/// Emulators: Auth on 127.0.0.1:9099, Firestore on 127.0.0.1:8080, project
/// `demo-pathfinder`, started with a copy of the repository's rules.
@MainActor
final class FirestoreRouteHistoryStoreEmulatorTests: XCTestCase {

    private static let host = "127.0.0.1"
    private static let firestorePort = 8080
    private static let authPort = 9099

    private struct Client {
        let auth: Auth
        let database: Firestore
    }

    /// An emulator can be set only before the first use, so one per process.
    private static var clients: [String: Client] = [:]

    private var owner: Client!
    private var userID = ""
    private var suite = ""
    private var defaults: UserDefaults!
    private var gate: RouteHistoryWriteGate!
    private var store: FirestoreRouteHistoryStore!
    private var tasks: [Task<Void, Never>] = []

    override func setUp() async throws {
        // Before anything of Firebase is used and before any suspension.
        for port in [Self.firestorePort, Self.authPort] {
            try XCTSkipUnless(
                Self.isListening(on: port),
                "Firebase emulators are not running: nothing listens on \(Self.host):\(port)."
            )
        }
        XCTAssertNil(FirebaseApp.app(), "The default app, the real project, must stay unconfigured")

        owner = try Self.client("owner", appID: "1:111:ios:aa11")
        userID = try await signInNewUser(owner)
        suite = "FirestoreRouteHistoryStoreEmulatorTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        gate = RouteHistoryWriteGate()
        store = FirestoreRouteHistoryStore(database: owner.database, defaults: defaults, gate: gate)
    }

    override func tearDown() async throws {
        tasks.forEach { $0.cancel() }
        tasks = []
        // A test that failed while offline must not leave the next one there.
        if let owner {
            try? await owner.database.enableNetwork()
        }
        for client in Self.clients.values {
            try? client.auth.signOut()
        }
        defaults?.removePersistentDomain(forName: suite)
    }

    // MARK: - Environment

    private static func isListening(on port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    private static func client(_ role: String, appID: String) throws -> Client {
        if let client = clients[role] { return client }
        let name = "emulator-route-history-\(role)"
        let options = FirebaseOptions(googleAppID: appID, gcmSenderID: "1")
        options.projectID = "demo-pathfinder"
        options.apiKey = "A" + String(repeating: "0", count: 38)
        if FirebaseApp.app(name: name) == nil {
            FirebaseApp.configure(name: name, options: options)
        }
        let app = try XCTUnwrap(FirebaseApp.app(name: name))

        let auth = Auth.auth(app: app)
        auth.useEmulator(withHost: host, port: authPort)
        let database = Firestore.firestore(app: app)
        database.useEmulator(withHost: host, port: firestorePort)
        // `useEmulator` sets only the host here, and the emulator has no TLS.
        let settings = database.settings
        settings.isSSLEnabled = false
        database.settings = settings

        // Nothing may be written unless both point at this machine.
        try XCTSkipUnless(app.options.projectID?.hasPrefix("demo-") == true, "Not a demo project")
        guard database.settings.host == "\(host):\(firestorePort)", !database.settings.isSSLEnabled else {
            XCTFail("Firestore is not local: \(database.settings.host)")
            throw RouteHistoryError.failed
        }
        let client = Client(auth: auth, database: database)
        clients[role] = client
        return client
    }

    private func signInNewUser(_ client: Client) async throws -> String {
        try? client.auth.signOut()
        let email = "e2e-\(UUID().uuidString.lowercased())@example.com"
        let user = try await client.auth.createUser(withEmail: email, password: "emulator-only").user
        // Only the Auth emulator issues unsigned tokens.
        let token = try await user.getIDToken()
        var header = String(token.prefix { $0 != "." })
        header += String(repeating: "=", count: (4 - header.count % 4) % 4)
        let decoded = Data(base64Encoded: header).map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard decoded.contains("\"none\"") else {
            XCTFail("The token was not issued by the emulator")
            throw RouteHistoryError.failed
        }
        return user.uid
    }

    // MARK: - Server access

    private func userDocument(_ userID: String, in client: Client? = nil) -> DocumentReference {
        (client ?? owner).database.collection("users").document(userID)
    }

    private func paths(_ userID: String, in client: Client? = nil) -> CollectionReference {
        userDocument(userID, in: client).collection("paths")
    }

    /// Returns once the server has answered every queued write.
    private func flush() async throws {
        let database = owner.database
        try await BoundedCompletion.wait(timeout: .seconds(30)) { finish in
            database.waitForPendingWrites(completion: finish)
        }
    }

    private func serverDocuments() async throws -> [QueryDocumentSnapshot] {
        try await flush()
        return try await paths(userID).getDocuments(source: .server).documents
    }

    /// The server's copy. A rejected write is repeated to report why.
    private func serverEntry(
        _ id: UUID,
        original: TravelRoute? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> RouteHistoryEntry {
        try await flush()
        let document = paths(userID).document(id.uuidString)
        let snapshot = try await document.getDocument(source: .server)
        if !snapshot.exists, let original {
            let fields = try RouteHistoryDocument.fields(for: original, id: id, destination: .work, userID: userID)
            do {
                try await document.setData(fields)
                XCTFail("The store did not write, but the same fields are accepted", file: file, line: line)
            } catch {
                XCTFail("The server rejects the route: \(error)", file: file, line: line)
            }
        }
        XCTAssertTrue(snapshot.exists, "Not on the server", file: file, line: line)
        XCTAssertFalse(snapshot.metadata.isFromCache, file: file, line: line)
        XCTAssertFalse(snapshot.metadata.hasPendingWrites, file: file, line: line)
        let fields = try XCTUnwrap(snapshot.data(), file: file, line: line)
        return try XCTUnwrap(RouteHistoryDocument.entry(id: id.uuidString, fields: fields), file: file, line: line)
    }

    /// The first page of the live stream that satisfies the condition.
    private func page(
        limit: Int = 30,
        file: StaticString = #filePath,
        line: UInt = #line,
        where matches: (RouteHistoryPage) -> Bool
    ) async throws -> RouteHistoryPage {
        let stream = store.entries(for: userID, limit: limit)
        var latest: RouteHistoryPage?
        var failure: (any Error)?
        let listening = Task {
            do {
                for try await page in stream { latest = page }
            } catch {
                failure = error
            }
        }
        defer { listening.cancel() }
        let met = await eventually(timeout: 20) { failure != nil || latest.map(matches) == true }
        if let failure { throw failure }
        XCTAssertTrue(met, "No matching page, last: \(latest?.entries.count ?? -1)", file: file, line: line)
        return try XCTUnwrap(latest, file: file, line: line)
    }

    /// Returns once queued. `confirmation()` of the result answers for the server.
    @discardableResult
    private func save(
        _ route: TravelRoute,
        id: UUID = UUID(),
        destination: Point = .work
    ) async throws -> RouteHistoryWrite {
        try await store.save(route, id: id, destination: destination, for: userID)
    }

    private func assertDenied(
        _ what: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("\(what) was allowed", file: file, line: line)
        } catch {
            let error = error as NSError
            XCTAssertEqual(error.domain, FirestoreErrorDomain, what, file: file, line: line)
            XCTAssertEqual(error.code, FirestoreErrorCode.permissionDenied.rawValue, what, file: file, line: line)
        }
    }

    // MARK: - Routes

    private var walking: TravelRoute {
        TravelRoute(
            mode: .walking,
            geometry: [
                Point(latitude: 50.4501234567, longitude: 30.5234567891),
                Point(latitude: -33.8688197, longitude: -151.2092955)
            ],
            duration: 612.5,
            distance: 903.25
        )
    }

    private var driving: TravelRoute {
        TravelRoute(mode: .driving, geometry: [.home, .work], duration: 21_600, distance: 540_000)
    }

    /// Real parser output from a hand-made `plan` body.
    private func transit() throws -> TravelRoute {
        let body = TransitousFixtures.body([
            TransitousFixtures.itinerary(from: 0, to: 40, transfers: 1, legs: [
                TransitousFixtures.leg("WALK", from: 0, to: 5, points: [
                    Point(latitude: 50.45, longitude: 30.52), Point(latitude: 50.451, longitude: 30.521)
                ], extra: ["from": ["name": "START"], "to": ["name": "Stop A", "tz": "Europe/Kyiv"]]),
                TransitousFixtures.leg("BUS", from: 7, to: 40, points: [
                    Point(latitude: 50.451, longitude: 30.521), Point(latitude: 49.84, longitude: 24.03)
                ], extra: [
                    "from": ["name": "Stop A", "tz": "Europe/Kyiv"],
                    "to": ["name": "END", "tz": "Europe/Warsaw"],
                    "routeShortName": "24", "headsign": "Центр", "realTime": true
                ])
            ])
        ])
        return try TransitousRouteParser.route(from: body)
    }

    private func assertSame(
        _ stored: TravelRoute,
        _ original: TravelRoute,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        func close(_ a: [Point], _ b: [Point]) {
            XCTAssertEqual(a.count, b.count, "points", file: file, line: line)
            for (a, b) in zip(a, b) {
                XCTAssertEqual(a.latitude, b.latitude, accuracy: 1e-6, file: file, line: line)
                XCTAssertEqual(a.longitude, b.longitude, accuracy: 1e-6, file: file, line: line)
            }
        }
        func close(_ a: Date?, _ b: Date?) {
            XCTAssertEqual(a == nil, b == nil, file: file, line: line)
            guard let a, let b else { return }
            XCTAssertEqual(a.timeIntervalSince(b), 0, accuracy: 0.001, file: file, line: line)
        }
        XCTAssertEqual(stored.mode, original.mode, file: file, line: line)
        XCTAssertEqual(stored.duration, original.duration, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(stored.distance, original.distance, file: file, line: line)
        close(stored.geometry, original.geometry)
        close(stored.departure, original.departure)
        close(stored.arrival, original.arrival)
        XCTAssertEqual(stored.legs.count, original.legs.count, file: file, line: line)
        for (a, b) in zip(stored.legs, original.legs) {
            XCTAssertEqual(a.kind, b.kind, file: file, line: line)
            XCTAssertEqual(a.lineName, b.lineName, file: file, line: line)
            XCTAssertEqual(a.headsign, b.headsign, file: file, line: line)
            XCTAssertEqual(a.fromName, b.fromName, file: file, line: line)
            XCTAssertEqual(a.toName, b.toName, file: file, line: line)
            XCTAssertEqual(a.departureTimeZone, b.departureTimeZone, file: file, line: line)
            XCTAssertEqual(a.arrivalTimeZone, b.arrivalTimeZone, file: file, line: line)
            XCTAssertEqual(a.duration, b.duration, accuracy: 1e-6, file: file, line: line)
            XCTAssertEqual(a.isRealTime, b.isRealTime, file: file, line: line)
            close(a.departure, b.departure)
            close(a.arrival, b.arrival)
            close(a.geometry, b.geometry)
        }
    }

    // MARK: - Rules control

    func testRules_areEnforcedByTheEmulator() async throws {
        let id = UUID()
        var fields = try RouteHistoryDocument.fields(for: walking, id: id, destination: .work, userID: userID)
        fields["unexpected"] = true
        await assertDenied("A document with an unknown field") {
            try await paths(userID).document(id.uuidString).setData(fields)
        }
    }

    // MARK: - Switch

    func testSwitchOff_writesNothing() async throws {
        XCTAssertFalse(store.isSavingEnabled(for: userID), "Off by default")

        let first = try await save(walking)
        let second = try await save(transit())

        XCTAssertFalse(first.isQueued)
        XCTAssertFalse(second.isQueued)
        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 0)
    }

    // MARK: - Saving

    private func assertRoundTrip(_ route: TravelRoute, file: StaticString = #filePath, line: UInt = #line) async throws {
        store.setSavingEnabled(true, for: userID)
        let id = UUID()

        let write = try await save(route, id: id)
        XCTAssertTrue(write.isQueued, file: file, line: line)
        try await write.confirmation()

        let stored = try await serverEntry(id, original: route, file: file, line: line)
        XCTAssertEqual(stored.destination, .work, file: file, line: line)
        XCTAssertEqual(stored.savedAt.timeIntervalSinceNow, 0, accuracy: 60, file: file, line: line)
        assertSame(stored.route, route, file: file, line: line)

        let listed = try await page(file: file, line: line) { !$0.entries.isEmpty }
        XCTAssertEqual(listed.entries.map(\.id), [id], file: file, line: line)
        XCTAssertFalse(listed.hasMore, file: file, line: line)
        if let entry = listed.entries.first {
            assertSame(entry.route, route, file: file, line: line)
        }
    }

    func testSave_walkingRoute_isAcceptedAndReadBack() async throws {
        try await assertRoundTrip(walking)
    }

    func testSave_drivingRoute_isAcceptedAndReadBack() async throws {
        try await assertRoundTrip(driving)
    }

    func testSave_parsedTransitRoute_isAcceptedAndReadBack() async throws {
        let route = try transit()
        XCTAssertNil(route.distance)
        XCTAssertEqual(route.legs.count, 2)
        XCTAssertEqual(route.legs.last?.arrivalTimeZone?.identifier, "Europe/Warsaw")

        try await assertRoundTrip(route)
    }

    func testSave_hugeRoute_isThinnedAndAccepted() async throws {
        store.setSavingEnabled(true, for: userID)
        let points = (0..<400_000).map {
            Point(latitude: 48 + Double($0) * 0.0000137, longitude: 24 + Double($0) * 0.0000211)
        }
        let id = UUID()

        let route = TravelRoute(mode: .driving, geometry: points, duration: 40_000, distance: 900_000)
        try await save(route, id: id).confirmation()

        let stored = try await serverEntry(id)
        XCTAssertLessThan(stored.route.geometry.count, points.count)
        XCTAssertGreaterThan(stored.route.geometry.count, 10_000)
    }

    func testSave_fortyLegsWithLongTexts_isAccepted() async throws {
        store.setSavingEnabled(true, for: userID)
        let text = String(repeating: "ї", count: 500)
        let leg = TransitLeg(
            kind: .trolleybus, lineName: text, headsign: text, fromName: text, toName: text,
            departure: TransitousFixtures.date(0), arrival: TransitousFixtures.date(1),
            duration: 60, isRealTime: false, geometry: [.home, .work]
        )
        let route = TravelRoute(
            mode: .transit, geometry: [.home, .work], duration: 2400, distance: nil,
            legs: Array(repeating: leg, count: 40),
            departure: TransitousFixtures.date(0), arrival: TransitousFixtures.date(40)
        )
        let id = UUID()

        try await save(route, id: id).confirmation()

        let stored = try await serverEntry(id, original: route)
        XCTAssertEqual(stored.route.legs.count, 40)
    }

    func testSameID_replacesTheEntry() async throws {
        store.setSavingEnabled(true, for: userID)
        let id = UUID()
        try await save(transit(), id: id)
        _ = try await serverEntry(id)

        try await save(driving, id: id).confirmation()

        let stored = try await serverEntry(id)
        assertSame(stored.route, driving)
        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 1)
    }

    // MARK: - Reading

    func testEntries_areNewestFirstLimitedAndReportHasMore() async throws {
        store.setSavingEnabled(true, for: userID)
        let ids = (0..<4).map { _ in UUID() }
        for id in ids {
            try await save(walking, id: id)
            try await flush()
        }

        let limited = try await page(limit: 3) { $0.entries.count == 3 && $0.hasMore }
        XCTAssertEqual(limited.entries.map(\.id), Array(ids.reversed().prefix(3)))

        let all = try await page(limit: 4) { $0.entries.count == 4 }
        XCTAssertEqual(all.entries.map(\.id), ids.reversed())
        XCTAssertFalse(all.hasMore)
    }

    func testUsage_countsPathsAndSumsStoredSizes() async throws {
        let empty = try await store.usage(for: userID)
        XCTAssertEqual(empty, RouteHistoryUsage())
        store.setSavingEnabled(true, for: userID)
        try await owner.database.disableNetwork()
        let ids = [UUID(), UUID(), UUID()]
        try await save(walking, id: ids[0])
        try await save(driving, id: ids[1])
        try await save(transit(), id: ids[2])
        for id in ids {
            let cached = try await paths(userID).document(id.uuidString).getDocument(source: .cache)
            XCTAssertTrue(cached.metadata.hasPendingWrites, "Must still be unsent")
        }
        try await owner.database.enableNetwork()

        // No flush and no confirmation: `usage` must wait for the pending writes.
        let usage = try await store.usage(for: userID)

        let documents = try await serverDocuments()
        let sizes = documents.compactMap { ($0.data()["sizeInBytes"] as? NSNumber)?.int64Value }
        XCTAssertEqual(sizes.count, 3)
        XCTAssertEqual(usage.count, 3)
        XCTAssertEqual(usage.sizeInBytes, sizes.reduce(0, +))
        XCTAssertGreaterThan(usage.sizeInBytes, 0)
    }

    // MARK: - Deletion

    func testDeleteOne_removesOnlyThatPath() async throws {
        store.setSavingEnabled(true, for: userID)
        let first = UUID()
        let second = UUID()
        try await save(walking, id: first)
        try await save(driving, id: second)
        _ = try await page { $0.entries.count == 2 }

        try await store.delete(id: first, for: userID)

        let documents = try await serverDocuments()
        XCTAssertEqual(documents.map(\.documentID), [second.uuidString])
        let listed = try await page { $0.entries.count == 1 }
        XCTAssertEqual(listed.entries.map(\.id), [second])
    }

    func testDeleteAll_removesMoreThanOneBatchAndKeepsTheSwitch() async throws {
        store.setSavingEnabled(true, for: userID)
        for _ in 0..<205 {
            try await save(walking)
        }
        let before = try await serverDocuments()
        XCTAssertEqual(before.count, 205)

        try await store.deleteAll(for: userID)

        let after = try await serverDocuments()
        XCTAssertEqual(after.count, 0)
        XCTAssertTrue(store.isSavingEnabled(for: userID))
        // Saving works again once the removal has ended.
        let id = UUID()
        try await save(walking, id: id).confirmation()
        _ = try await serverEntry(id, original: walking)
    }

    // MARK: - Premium rules

    private func assertPremiumDenied(_ value: Any, file: StaticString = #filePath, line: UInt = #line) async {
        var fields = UserDocument.premiumFields(for: .pro)
        fields[UserDocument.premiumField] = value
        await assertDenied("The plan \(value)", file: file, line: line) {
            try await userDocument(userID).setData(fields, merge: true)
        }
    }

    func testPremiumStore_ownerWritesAndReadsThePlan() async throws {
        let premium = FirestorePremiumStore(database: owner.database)
        let before = try await premium.premiumPlan(for: userID)
        XCTAssertNil(before)

        try await premium.setPremiumPlan(.pro, for: userID)

        let after = try await premium.premiumPlan(for: userID)
        XCTAssertEqual(after, .pro)
    }

    func testRules_refuseAnUnknownPlanAndAnotherUsersDocument() async throws {
        for value in ["gold", "PRO", ""] {
            await assertPremiumDenied(value)
        }
        await assertPremiumDenied(1)

        let other = try Self.client("other", appID: "1:222:ios:bb22")
        _ = try await signInNewUser(other)
        let document = userDocument(userID, in: other)
        await assertDenied("Setting another user's plan") {
            try await document.setData(UserDocument.premiumFields(for: .pro), merge: true)
        }
    }

    // MARK: - Removing the plan

    private func serverUser() async throws -> DocumentSnapshot {
        try await userDocument(userID).getDocument(source: .server)
    }

    /// Writes the user document past the rules, as only the emulator allows, to
    /// hold what a newer version of the app could have stored.
    private func seedUnknownPlan(_ value: String) async throws {
        let url = try XCTUnwrap(URL(string: "http://\(Self.host):\(Self.firestorePort)"
            + "/v1/projects/demo-pathfinder/databases/(default)/documents/users/\(userID)"))
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["premium": ["stringValue": value]]
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    func testPremiumStore_removeKeepsTheOtherFieldsAndTheSavedPaths() async throws {
        let premium = FirestorePremiumStore(database: owner.database)
        try await userDocument(userID).setData([
            "displayName": "Emulator User",
            "email": "emulator@example.com",
            "provider": "google",
            "createdAt": Timestamp(date: Date(timeIntervalSince1970: 1_700_000_000)),
            "lastActiveAt": FieldValue.serverTimestamp()
        ])
        try await premium.setPremiumPlan(.pro, for: userID)
        store.setSavingEnabled(true, for: userID)
        let id = UUID()
        try await save(walking, id: id)
        try await flush()
        let beforeSnapshot = try await serverUser()
        let before = try XCTUnwrap(beforeSnapshot.data())
        XCTAssertEqual(before["premium"] as? String, "pro")

        try await premium.removePremiumPlan(for: userID)

        let afterSnapshot = try await serverUser()
        let after = try XCTUnwrap(afterSnapshot.data())
        XCTAssertEqual(Set(after.keys), Set(before.keys).subtracting(["premium"]))
        for key in ["displayName", "email", "provider"] {
            XCTAssertEqual(after[key] as? String, before[key] as? String, key)
        }
        XCTAssertEqual(after["createdAt"] as? Timestamp, before["createdAt"] as? Timestamp)
        let plan = try await premium.premiumPlan(for: userID)
        XCTAssertNil(plan)
        let paths = try await serverDocuments()
        XCTAssertEqual(paths.map(\.documentID), [id.uuidString])
    }

    func testPremiumStore_removeWithoutADocument_createsNone() async throws {
        let before = try await serverUser()
        XCTAssertFalse(before.exists)

        try await FirestorePremiumStore(database: owner.database).removePremiumPlan(for: userID)

        let after = try await serverUser()
        XCTAssertFalse(after.exists)
    }

    func testPremiumStore_removeWithoutAPlan_changesNothing() async throws {
        try await userDocument(userID).setData([
            "email": "emulator@example.com",
            "lastActiveAt": FieldValue.serverTimestamp()
        ])
        let beforeSnapshot = try await serverUser()
        let before = try XCTUnwrap(beforeSnapshot.data())

        try await FirestorePremiumStore(database: owner.database).removePremiumPlan(for: userID)

        let afterSnapshot = try await serverUser()
        let after = try XCTUnwrap(afterSnapshot.data())
        XCTAssertEqual(Set(after.keys), ["email", "lastActiveAt"])
        XCTAssertEqual(after["email"] as? String, "emulator@example.com")
        XCTAssertEqual(after["lastActiveAt"] as? Timestamp, before["lastActiveAt"] as? Timestamp)
    }

    func testPremiumStore_removeOfAnUnknownPlan_throwsAndLeavesIt() async throws {
        try await seedUnknownPlan("gold")

        do {
            try await FirestorePremiumStore(database: owner.database).removePremiumPlan(for: userID)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? PremiumError, .unrecognizedPlan, "\(error)")
        }

        let after = try await serverUser()
        XCTAssertEqual(after.data()?["premium"] as? String, "gold")
    }

    func testPremiumStore_removeOfAnotherUsersPlan_isDenied() async throws {
        try await FirestorePremiumStore(database: owner.database).setPremiumPlan(.pro, for: userID)
        let other = try Self.client("other", appID: "1:222:ios:bb22")
        _ = try await signInNewUser(other)
        let userID = userID

        await assertDenied("Removing another user's plan") {
            try await FirestorePremiumStore(database: other.database).removePremiumPlan(for: userID)
        }

        let after = try await serverUser()
        XCTAssertEqual(after.data()?["premium"] as? String, "pro")
    }

    // MARK: - Rejection and offline

    /// The store can build this document, but the rules refuse a negative duration.
    private var rejectedByRules: TravelRoute {
        TravelRoute(mode: .walking, geometry: [.home, .work], duration: -1, distance: 1)
    }

    func testRuleRejection_reachesConfirmationAsFailed() async throws {
        store.setSavingEnabled(true, for: userID)

        let write = try await save(rejectedByRules)
        XCTAssertTrue(write.isQueued)
        do {
            try await write.confirmation()
            XCTFail("A rejected write was confirmed")
        } catch {
            XCTAssertEqual(error as? RouteHistoryError, .failed)
        }

        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 0)
    }

    func testRuleRejection_isShownByRouteSavingAndARetryIsRejectedAgain() async throws {
        store.setSavingEnabled(true, for: userID)
        let observed = ObservedStore(store)
        let userID = userID
        let saving = RouteSaving(store: observed, currentUserID: { userID })

        saving.show(rejectedByRules, id: UUID(), destination: .work)
        await wait { saving.hasFailed }
        XCTAssertTrue(saving.canRetry)

        saving.retry()
        XCTAssertFalse(saving.hasFailed)
        await wait { observed.finishedSaves == 2 && saving.hasFailed }
        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 0)
    }

    func testOffline_savesAreQueuedAtOnceAndArriveAfterReconnecting() async throws {
        store.setSavingEnabled(true, for: userID)
        try await owner.database.disableNetwork()
        let ids = (0..<5).map { _ in UUID() }

        let start = ContinuousClock.now
        var writes: [RouteHistoryWrite] = []
        for id in ids {
            writes.append(try await save(walking, id: id))
        }
        // One rejection timeout is 3 s, so none of them was waited for.
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
        XCTAssertTrue(writes.allSatisfy(\.isQueued))
        // No answer counts as success.
        try await writes[0].confirmation()
        let listed = try await page { $0.entries.count == 5 }
        XCTAssertEqual(listed.entries.count, 5)

        try await owner.database.enableNetwork()

        let documents = try await serverDocuments()
        XCTAssertEqual(Set(documents.map(\.documentID)), Set(ids.map(\.uuidString)))
    }

    func testOffline_routeSavingHandsOverEveryRouteWithoutFailure() async throws {
        store.setSavingEnabled(true, for: userID)
        try await owner.database.disableNetwork()
        let observed = ObservedStore(store)
        let userID = userID
        let saving = RouteSaving(store: observed, currentUserID: { userID })

        let start = ContinuousClock.now
        for _ in 0..<3 {
            saving.show(walking, id: UUID(), destination: .work)
        }
        await wait { observed.finishedSaves == 3 }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
        XCTAssertFalse(saving.hasFailed)

        try await owner.database.enableNetwork()
        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 3)
        XCTAssertFalse(saving.hasFailed)
    }

    // MARK: - User document

    private var authenticatedUser: AuthenticatedUser {
        AuthenticatedUser(
            id: userID,
            displayName: "Emulator User",
            email: "emulator@example.com",
            photoURL: URL(string: "https://example.com/a.png"),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    func testUserStore_deleteRemovesPathsAndDocumentAndBlocksSaving() async throws {
        let userStore = FirestoreUserStore(database: owner.database, gate: gate)
        userStore.saveSignIn(of: authenticatedUser, provider: .google)
        try await flush()
        let created = try await userDocument(userID).getDocument(source: .server)
        XCTAssertTrue(created.exists, "Sign-in data was rejected")
        userStore.saveActivity(of: authenticatedUser, provider: nil)
        try await flush()
        let updated = try await userDocument(userID).getDocument(source: .server)
        XCTAssertEqual(updated.data()?["email"] as? String, "emulator@example.com")

        store.setSavingEnabled(true, for: userID)
        try await save(walking)
        try await save(transit())

        try await userStore.delete(userID: userID)

        let removed = try await userDocument(userID).getDocument(source: .server)
        XCTAssertFalse(removed.exists)
        let left = try await serverDocuments()
        XCTAssertEqual(left.count, 0)

        try await save(driving)
        let whileDeleting = try await serverDocuments()
        XCTAssertEqual(whileDeleting.count, 0, "Saving stays blocked until the deletion has ended")
        userStore.endDeletion(userID: userID)
        let id = UUID()
        try await save(driving, id: id)
        _ = try await serverEntry(id, original: driving)
    }

    // MARK: - Privacy

    func testAnotherUser_cannotReadChangeOrDeleteThePaths() async throws {
        store.setSavingEnabled(true, for: userID)
        let id = UUID()
        try await save(walking, id: id)
        _ = try await serverEntry(id, original: walking)

        let other = try Self.client("other", appID: "1:222:ios:bb22")
        let otherID = try await signInNewUser(other)
        XCTAssertNotEqual(otherID, userID)
        let document = paths(userID, in: other).document(id.uuidString)
        let fields = try RouteHistoryDocument.fields(for: driving, id: id, destination: .work, userID: userID)

        await assertDenied("Reading a path") { _ = try await document.getDocument(source: .server) }
        await assertDenied("Listing paths") { _ = try await paths(userID, in: other).getDocuments(source: .server) }
        await assertDenied("Replacing a path") { try await document.setData(fields) }
        await assertDenied("Deleting a path") { try await document.delete() }

        let otherStore = FirestoreRouteHistoryStore(database: other.database, defaults: defaults, gate: gate)
        do {
            _ = try await otherStore.usage(for: userID)
            XCTFail("Usage of another user was answered")
        } catch {
            XCTAssertEqual(error as? RouteHistoryError, .failed)
        }
        var streamError: (any Error)?
        let listening = Task {
            do {
                for try await page in otherStore.entries(for: userID, limit: 10) {
                    XCTAssertTrue(page.entries.isEmpty, "Another user's paths were listed")
                }
            } catch {
                streamError = error
            }
        }
        tasks.append(listening)
        let failed = await eventually(timeout: 20) { streamError != nil }
        XCTAssertTrue(failed)
        XCTAssertEqual(streamError as? RouteHistoryError, .failed)

        let kept = try await serverEntry(id)
        assertSame(kept.route, walking)
    }

    // MARK: - Through the view models

    /// Forwards everything to the real store and tells when a save has returned.
    private final class ObservedStore: RouteHistoryStoring {
        private let base: FirestoreRouteHistoryStore
        private(set) var finishedSaves = 0

        init(_ base: FirestoreRouteHistoryStore) { self.base = base }

        func isSavingEnabled(for userID: String) -> Bool { base.isSavingEnabled(for: userID) }
        func hasChosenSaving(for userID: String) -> Bool { base.hasChosenSaving(for: userID) }
        func savingActivations(for userID: String) -> Int { base.savingActivations(for: userID) }
        func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
            base.setSavingEnabled(isEnabled, for: userID)
        }
        func clearPreference(for userID: String) { base.clearPreference(for: userID) }
        func save(
            _ route: TravelRoute,
            id: UUID,
            destination: Point,
            for userID: String
        ) async throws -> RouteHistoryWrite {
            defer { finishedSaves += 1 }
            return try await base.save(route, id: id, destination: destination, for: userID)
        }
        func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error> {
            base.entries(for: userID, limit: limit)
        }
        func usage(for userID: String) async throws -> RouteHistoryUsage { try await base.usage(for: userID) }
        func delete(id: UUID, for userID: String) async throws { try await base.delete(id: id, for: userID) }
        func deleteAll(for userID: String) async throws { try await base.deleteAll(for: userID) }
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(timeout: 20, condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func mainScreen(
        _ observed: ObservedStore
    ) async -> (MainViewModel, FakeRouteProvider) {
        let routes = FakeRouteProvider()
        let locations = FakeLocationProvider()
        let userID = userID
        let viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            routeHistoryStore: observed,
            currentUserID: { userID }
        )
        tasks.append(Task { await viewModel.observeLocation() })
        await wait { locations.isObserved }
        locations.send(LocationSnapshot(authorization: .authorized, location: .home))
        await wait { viewModel.location.location == .home }
        return (viewModel, routes)
    }

    private func answer(_ routes: FakeRouteProvider, _ index: Int, with route: TravelRoute) async {
        await wait { routes.isPending(index) }
        routes.answer(index, with: .success(route))
    }

    func testMainViewModel_loadedRouteAppearsInTheHistory() async throws {
        store.setSavingEnabled(true, for: userID)
        let observed = ObservedStore(store)
        let (main, routes) = await mainScreen(observed)
        let userID = userID
        let history = RouteHistoryViewModel(store: observed, currentUserID: { userID })
        tasks.append(Task { await history.observe() })

        main.setDestination(.work)
        await answer(routes, 0, with: walking)

        await wait { history.entries.count == 1 }
        XCTAssertEqual(history.availability, .available)
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.destination, .work)
        assertSame(entry.route, walking)
        let stored = try await serverEntry(entry.id, original: walking)
        assertSame(stored.route, walking)

        // Another mode for the same destination replaces the entry.
        main.selectTravelMode(.driving)
        await answer(routes, 1, with: driving)
        await wait { history.entries.first?.route.mode == .driving }
        let replaced = try await serverDocuments()
        XCTAssertEqual(replaced.map(\.documentID), [entry.id.uuidString])

        // A new destination is a new entry.
        main.setDestination(.home)
        await answer(routes, 2, with: walking)
        await wait { history.entries.count == 2 }
        XCTAssertEqual(history.entries.last?.id, entry.id)
    }

    func testMainViewModel_undecided_offerThenAcceptPutsTheRouteOnTheServer() async throws {
        let observed = ObservedStore(store)
        let (main, routes) = await mainScreen(observed)
        let userID = userID
        let history = RouteHistoryViewModel(store: observed, currentUserID: { userID })
        tasks.append(Task { await history.observe() })

        main.setDestination(.work)
        await answer(routes, 0, with: walking)
        await wait { observed.finishedSaves == 1 }

        XCTAssertEqual(main.routeState, .loaded(walking))
        XCTAssertTrue(main.saving.isOfferVisible)
        let documents = try await serverDocuments()
        XCTAssertEqual(documents.count, 0)
        XCTAssertEqual(history.availability, .empty)

        main.saving.acceptOffer()

        await wait { history.entries.count == 1 }
        XCTAssertFalse(main.saving.isOfferVisible)
        let entry = try XCTUnwrap(history.entries.first)
        let stored = try await serverEntry(entry.id, original: walking)
        assertSame(stored.route, walking)
        main.saving.refresh()
        let after = try await serverDocuments()
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(observed.finishedSaves, 2)
    }

    func testMainViewModel_switchTurnedOnElsewhere_refreshSavesTheShownRoute() async throws {
        store.setSavingEnabled(false, for: userID)
        let observed = ObservedStore(store)
        let (main, routes) = await mainScreen(observed)

        main.setDestination(.work)
        await answer(routes, 0, with: walking)
        await wait { observed.finishedSaves == 1 }
        XCTAssertFalse(main.saving.isOfferVisible)
        let before = try await serverDocuments()
        XCTAssertEqual(before.count, 0)

        store.setSavingEnabled(true, for: userID)
        main.saving.refresh()
        await wait { observed.finishedSaves == 2 }

        let after = try await serverDocuments()
        XCTAssertEqual(after.count, 1)
    }
}
