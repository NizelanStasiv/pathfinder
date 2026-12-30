import XCTest
@testable import Pathfinder

/// Runs against a temporary folder and a private defaults suite.
@MainActor
final class FileRouteHistoryStoreTests: XCTestCase {

    private var base: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var store: FileRouteHistoryStore!

    private var root: URL { base.appending(path: "RouteHistory", directoryHint: .isDirectory) }

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        suite = "FileRouteHistoryStoreTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        store = FileRouteHistoryStore(baseURL: base, defaults: defaults)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        try? FileManager.default.removeItem(at: base)
        defaults.removePersistentDomain(forName: suite)
    }

    private func route(duration: TimeInterval = 60, points: Int = 2) -> TravelRoute {
        TravelRoute(
            mode: .walking,
            geometry: (0..<points).map { GeoPoint(latitude: 50 + Double($0) / 1000, longitude: 30) },
            duration: duration,
            distance: 10
        )
    }

    private func save(
        _ route: TravelRoute? = nil, id: UUID = UUID(), for user: String = "user-1", limit: Int? = nil
    ) async throws {
        try await store.save(route ?? self.route(), id: id, destination: .work, for: user, limit: limit)
    }

    /// Saves one record per age, in the given order. A larger age is older.
    private func saveRecords(aged ages: [Int], for user: String = "user-1") async throws -> [UUID] {
        var ids: [UUID] = []
        for age in ages {
            let id = UUID()
            try await save(id: id, for: user)
            try setModificationDate(Date(timeIntervalSinceNow: -Double(age) * 3_600), of: id)
            ids.append(id)
        }
        return ids
    }

    /// Trimming goes by this date, so the tests set it instead of waiting.
    private func setModificationDate(_ date: Date, of id: UUID) throws {
        let file = try XCTUnwrap(files().first { $0.lastPathComponent == "\(id.uuidString).json" })
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    private func storedNames() -> Set<String> {
        Set(files().map(\.lastPathComponent))
    }

    private func names(_ ids: [UUID]) -> Set<String> {
        Set(ids.map { "\($0.uuidString).json" })
    }

    private func files() -> [URL] {
        let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey])
        return (enumerator?.allObjects as? [URL] ?? []).filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    private func size(of files: [URL]) throws -> Int64 {
        try files.reduce(0) {
            $0 + Int64(try Data(contentsOf: $1).count)
        }
    }

    private func decode(_ file: URL) throws -> RouteHistoryRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(RouteHistoryRecord.self, from: Data(contentsOf: file))
    }

    func testSavingIsOffByDefault_andSavesNothing() async throws {
        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))

        try await save()

        XCTAssertEqual(files(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage, RouteHistoryUsage())
    }

    func testPreference_persistsIntoANewStore() {
        store.setSavingEnabled(true, for: "user-1")

        let other = FileRouteHistoryStore(baseURL: base, defaults: defaults)

        XCTAssertTrue(other.isSavingEnabled(for: "user-1"))
        XCTAssertFalse(other.isSavingEnabled(for: "user-2"))
    }

    func testSave_usageMatchesRealFiles() async throws {
        store.setSavingEnabled(true, for: "user-1")

        try await save(route(points: 2))
        try await save(route(points: 500))

        let written = files()
        XCTAssertEqual(written.count, 2)
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage.count, 2)
        XCTAssertEqual(usage.sizeInBytes, try size(of: written))
        XCTAssertGreaterThan(usage.sizeInBytes, 0)
    }

    func testSave_sameID_overwrites() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let id = UUID()

        try await save(route(duration: 1, points: 500), id: id)
        try await save(route(duration: 2), id: id)

        let written = files()
        XCTAssertEqual(written.map(\.lastPathComponent), ["\(id.uuidString).json"])
        XCTAssertEqual(try decode(XCTUnwrap(written.first)).duration, 2)
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage, RouteHistoryUsage(count: 1, sizeInBytes: try size(of: written)))
    }

    func testUsers_areSeparatedAndTheirIDsStayOffTheDisk() async throws {
        store.setSavingEnabled(true, for: "alice@example.com")
        store.setSavingEnabled(true, for: "../bob")

        try await save(for: "alice@example.com")
        try await save(for: "../bob")
        try await save(for: "../bob")

        let alice = try await store.usage(for: "alice@example.com")
        let bob = try await store.usage(for: "../bob")
        XCTAssertEqual(alice.count, 1)
        XCTAssertEqual(bob.count, 2)
        for file in files() {
            XCTAssertTrue(file.path.contains("/RouteHistory/"), file.path)
            XCTAssertFalse(file.path.contains("alice"), file.path)
            XCTAssertFalse(file.path.contains("bob"), file.path)
        }
        for key in defaults.dictionaryRepresentation().keys {
            XCTAssertFalse(key.contains("alice"), key)
        }
    }

    func testTurningOff_keepsDataAndStopsSaving() async throws {
        store.setSavingEnabled(true, for: "user-1")
        try await save()

        store.setSavingEnabled(false, for: "user-1")
        try await save()

        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage.count, 1)
    }

    func testDeleteAll_removesOnlyThatUsersFilesAndPreference() async throws {
        for user in ["user-1", "user-2"] {
            store.setSavingEnabled(true, for: user)
            try await save(for: user)
        }

        try await store.deleteAll(for: "user-1")

        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))
        XCTAssertTrue(store.isSavingEnabled(for: "user-2"))
        XCTAssertEqual(files().count, 1)
        let first = try await store.usage(for: "user-1")
        let second = try await store.usage(for: "user-2")
        XCTAssertEqual(first, RouteHistoryUsage())
        XCTAssertEqual(second.count, 1)
    }

    func testDeleteAll_withNothingStored_succeeds() async throws {
        try await store.deleteAll(for: "nobody")
        try await store.deleteAll(for: "nobody")

        XCTAssertEqual(files(), [])
    }

    func testSaveAfterDeleteAll_recreatesNothing() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let id = UUID()
        try await save(id: id)
        try await store.deleteAll(for: "user-1")

        try await save(id: id)

        XCTAssertEqual(files(), [])
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage, RouteHistoryUsage())
    }

    func testDeleteAll_whenRemovalFails_throwsButStopsSaving() async throws {
        store.setSavingEnabled(true, for: "user-1")
        try await save()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)

        do {
            try await store.deleteAll(for: "user-1")
            XCTFail("Expected an error")
        } catch {}

        XCTAssertFalse(store.isSavingEnabled(for: "user-1"))
    }

    // MARK: - Limit

    func testSave_overTheLimit_removesTheOldestByModificationDate() async throws {
        store.setSavingEnabled(true, for: "user-1")
        // Created out of age order, so that creation order cannot pass for age.
        let ids = try await saveRecords(aged: [2, 3, 1])
        let new = UUID()

        try await save(id: new, limit: 3)

        XCTAssertEqual(storedNames(), names([ids[0], ids[2], new]))
        let usage = try await store.usage(for: "user-1")
        XCTAssertEqual(usage.count, 3)
    }

    func testSave_farOverTheLimit_keepsTheNewestOnes() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let ids = try await saveRecords(aged: [5, 1, 4, 2, 3])
        let new = UUID()

        try await save(id: new, limit: 3)

        XCTAssertEqual(storedNames(), names([ids[1], ids[3], new]))
    }

    func testSave_atTheFreeLimit_removesNothingUntilOneMore() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let limit = PremiumStatus.freeHistoryLimit
        let ids = try await saveRecords(aged: Array((1..<limit).reversed()))
        let tenth = UUID()

        try await save(id: tenth, limit: limit)
        XCTAssertEqual(storedNames(), names(ids + [tenth]))

        let eleventh = UUID()
        try await save(id: eleventh, limit: limit)

        XCTAssertEqual(storedNames(), names(Array(ids.dropFirst()) + [tenth, eleventh]))
    }

    func testSave_sameIDAtTheLimit_evictsNone() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let ids = try await saveRecords(aged: [3, 2, 1])

        // The oldest record is saved again.
        try await save(id: ids[0], limit: 3)

        XCTAssertEqual(storedNames(), names(ids))
    }

    func testSave_neverRemovesTheSavedRecord_evenWhenOthersLookNewer() async throws {
        store.setSavingEnabled(true, for: "user-1")
        // Negative ages are dates in the future, as after a clock change.
        let ids = try await saveRecords(aged: [-2, -1])
        let new = UUID()

        try await save(id: new, limit: 2)

        XCTAssertEqual(storedNames(), names([ids[0], new]))
    }

    func testSave_withoutLimit_trimsNothing() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let ids = try await saveRecords(aged: Array(1...12))
        let new = UUID()

        try await save(id: new, limit: nil)

        XCTAssertEqual(storedNames(), names(ids + [new]))
    }

    func testSave_limitOneOrLess_keepsOnlyTheSavedRecord() async throws {
        store.setSavingEnabled(true, for: "user-1")
        for limit in [1, 0] {
            _ = try await saveRecords(aged: [2, 1])
            let new = UUID()

            try await save(id: new, limit: limit)

            XCTAssertEqual(storedNames(), names([new]), "limit \(limit)")
        }
    }

    func testSave_whileSavingIsOff_trimsNothing() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let ids = try await saveRecords(aged: [3, 2, 1])
        store.setSavingEnabled(false, for: "user-1")

        try await save(limit: 1)

        XCTAssertEqual(storedNames(), names(ids))
    }

    func testTrimming_leavesOtherFilesAndDoesNotCountThem() async throws {
        store.setSavingEnabled(true, for: "user-1")
        let ids = try await saveRecords(aged: [1])
        let folder = try XCTUnwrap(files().first).deletingLastPathComponent()
        for name in ["notes.txt", "leftover"] {
            let file = folder.appending(path: name)
            try Data("x".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: file.path)
        }
        let new = UUID()

        try await save(id: new, limit: 2)

        XCTAssertEqual(storedNames(), names(ids + [new]).union(["notes.txt", "leftover"]))
    }

    func testTrimming_leavesOtherUsersRecords() async throws {
        store.setSavingEnabled(true, for: "user-1")
        store.setSavingEnabled(true, for: "user-2")
        let others = try await saveRecords(aged: [30, 20, 10], for: "user-2")
        _ = try await saveRecords(aged: [2, 1])
        let new = UUID()

        try await save(id: new, limit: 1)

        XCTAssertEqual(storedNames(), names(others + [new]))
        let usage = try await store.usage(for: "user-2")
        XCTAssertEqual(usage.count, 3)
    }

    func testUsage_ignoresOtherFiles() async throws {
        store.setSavingEnabled(true, for: "user-1")
        try await save()
        let record = try XCTUnwrap(files().first)
        let folder = record.deletingLastPathComponent()
        try Data(count: 5_000).write(to: folder.appending(path: "notes.txt"))
        try Data(count: 5_000).write(to: folder.appending(path: "leftover"))

        let usage = try await store.usage(for: "user-1")

        XCTAssertEqual(usage, RouteHistoryUsage(count: 1, sizeInBytes: try size(of: [record])))
    }

    func testSave_excludesHistoryFromBackup() async throws {
        store.setSavingEnabled(true, for: "user-1")

        try await save()

        let fresh = URL(filePath: root.path, directoryHint: .isDirectory)
        let values = try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testSave_whenBaseIsAFile_throws() async throws {
        let file = base.appending(path: "occupied")
        try Data("x".utf8).write(to: file)
        let broken = FileRouteHistoryStore(baseURL: file, defaults: defaults)
        broken.setSavingEnabled(true, for: "user-1")

        do {
            try await broken.save(route(), id: UUID(), destination: .work, for: "user-1", limit: 10)
            XCTFail("Expected an error")
        } catch {}

        XCTAssertEqual(try Data(contentsOf: file), Data("x".utf8))
    }

    func testSavedRecord_roundTripsTransitLegsAndTimeZones() async throws {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        let arrival = departure.addingTimeInterval(900)
        let leg = TransitLeg(
            kind: .tram, lineName: "4", headsign: "Center", fromName: "A", toName: "B",
            departure: departure, arrival: arrival, duration: 900, isRealTime: true,
            geometry: [.home, .work],
            departureTimeZone: TimeZone(identifier: "Europe/Kyiv"),
            arrivalTimeZone: TimeZone(identifier: "Europe/Warsaw")
        )
        let walk = TransitLeg(
            kind: .walk, lineName: nil, headsign: nil, fromName: nil, toName: nil,
            departure: arrival, arrival: arrival.addingTimeInterval(60), duration: 60, isRealTime: false,
            geometry: []
        )
        let route = TravelRoute(
            mode: .transit, geometry: [.home, .work], duration: 960, distance: nil,
            legs: [leg, walk], departure: departure, arrival: arrival.addingTimeInterval(60)
        )
        store.setSavingEnabled(true, for: "user-1")
        let id = UUID()
        let before = Date(timeIntervalSinceNow: -1)

        try await save(route, id: id)

        let record = try decode(XCTUnwrap(files().first))
        XCTAssertEqual(
            record,
            RouteHistoryRecord(route: route, id: id, destination: .work, savedAt: record.savedAt)
        )
        XCTAssertGreaterThanOrEqual(record.savedAt, before)
        XCTAssertLessThanOrEqual(record.savedAt, Date(timeIntervalSinceNow: 1))
        XCTAssertEqual(record.schemaVersion, 1)
        XCTAssertEqual(record.destination, .init(.work))
        XCTAssertEqual(record.mode, "transit")
        XCTAssertNil(record.distance)
        XCTAssertEqual(record.departure, departure)
        XCTAssertEqual(record.legs.map(\.kind), ["tram", "walk"])
        XCTAssertEqual(record.legs[0].departureTimeZone, "Europe/Kyiv")
        XCTAssertEqual(record.legs[0].arrivalTimeZone, "Europe/Warsaw")
        XCTAssertNil(record.legs[1].departureTimeZone)

        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: XCTUnwrap(files().first))) as? [String: Any]
        )
        XCTAssertEqual(json["departure"] as? Double, 1_800_000_000_000)
    }

    /// These strings are on disk, so renaming a case must not change them.
    func testStoredStrings_areStable() {
        XCTAssertEqual(
            [TravelMode.walking, .driving, .transit].map(RouteHistoryRecord.storedValue(of:)),
            ["walking", "driving", "transit"]
        )
        let kinds: [TransitLeg.Kind] = [.walk, .bus, .trolleybus, .tram, .subway, .rail, .ferry, .other]
        XCTAssertEqual(
            kinds.map(RouteHistoryRecord.storedValue(of:)),
            ["walk", "bus", "trolleybus", "tram", "subway", "rail", "ferry", "other"]
        )
    }

    func testInertStore_keepsNothing() async throws {
        let inert = InertRouteHistoryStore()
        inert.setSavingEnabled(true, for: "user-1")

        try await inert.save(route(), id: UUID(), destination: .work, for: "user-1", limit: 1)
        let usage = try await inert.usage(for: "user-1")
        try await inert.deleteAll(for: "user-1")

        XCTAssertFalse(inert.isSavingEnabled(for: "user-1"))
        XCTAssertEqual(usage, RouteHistoryUsage())
    }
}
