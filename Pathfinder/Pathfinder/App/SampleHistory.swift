//
//  SampleHistory.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

#if DEBUG
import Foundation

extension AppDependencies {
    /// A signed-in user with a filled history, for UI tests and visual checks.
    /// Nothing reaches Firebase. `showsMap` draws the real map under the paths.
    /// With `isUndecided` the history is empty and saving was never chosen.
    /// Location and routes are then faked, so that a live route can be built.
    static func sample(showsMap: Bool, isUndecided: Bool = false) -> AppDependencies {
        AppDependencies(
            authenticationService: SampleAuthenticationService(),
            routeProvider: isUndecided ? SampleRouteProvider() : InertRouteProvider(),
            offlineMapProvider: InertOfflineMapProvider(),
            locationProvider: isUndecided ? SampleLocationProvider() : InertLocationProvider(),
            transitDirectionsOpener: InertTransitDirectionsOpener(),
            mapRendering: showsMap ? .mapbox : .placeholder,
            routeHistoryStore: isUndecided
                ? SampleRouteHistoryStore(count: 0, choice: nil)
                : SampleRouteHistoryStore(),
            premiumStatus: PremiumStatus(store: SamplePremiumStore())
        )
    }
}

final class SampleAuthenticationService: AuthenticationServicing {
    nonisolated static let userID = "sample-user"

    private(set) var currentUser: AuthenticatedUser? = AuthenticatedUser(
        id: userID,
        displayName: "Sample User",
        email: "sample@example.com",
        photoURL: nil,
        createdAt: nil
    )

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        throw AuthenticationError.notConfigured
    }

    func signOut() throws {
        currentUser = nil
    }

    func deleteAccount() async throws {
        currentUser = nil
    }

    func recordActivity() {}

    func handle(_ url: URL) -> Bool { false }
}

/// Remembers the plans, so that the subscription can be bought and restored by hand.
final class SamplePremiumStore: PremiumStoring {
    private var plans: [String: PremiumPlan] = [:]

    func premiumPlan(for userID: String) async throws -> PremiumPlan? { plans[userID] }

    func setPremiumPlan(_ plan: PremiumPlan, for userID: String) async throws {
        plans[userID] = plan
    }
}

/// Access is granted and the user stands still.
struct SampleLocationProvider: LocationProviding {
    func updates() -> AsyncStream<LocationSnapshot> {
        AsyncStream {
            $0.yield(LocationSnapshot(
                authorization: .authorized,
                location: GeoPoint(latitude: 50.4501, longitude: 30.5234)
            ))
            $0.finish()
        }
    }

    func requestAuthorization() {}
}

/// A straight route, without network. Long press the placeholder map to ask for it.
struct SampleRouteProvider: RouteProviding {
    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        TravelRoute(mode: mode, geometry: [origin, destination], duration: 900, distance: 1_200)
    }
}

/// An in-memory history of one user.
final class SampleRouteHistoryStore: RouteHistoryStoring {
    private var saved: [RouteHistoryEntry]
    private var choice: Bool?
    private var activations = 0
    private var listeners: [UUID: (limit: Int, continuation: AsyncThrowingStream<RouteHistoryPage, any Error>.Continuation)] = [:]

    init(count: Int = 15, now: Date = .now, choice: Bool? = true) {
        self.choice = choice
        saved = (0..<count).map { Self.entry($0, now: now) }
    }

    func isSavingEnabled(for userID: String) -> Bool { choice == true }

    func hasChosenSaving(for userID: String) -> Bool { choice != nil }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
        if isEnabled, choice != true {
            activations += 1
        }
        choice = isEnabled
    }

    func savingActivations(for userID: String) -> Int { activations }

    func clearPreference(for userID: String) {
        choice = nil
    }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String
    ) async throws -> RouteHistoryWrite {
        guard choice == true else { return .skipped }
        saved.removeAll { $0.id == id }
        saved.insert(RouteHistoryEntry(id: id, savedAt: .now, destination: destination, route: route), at: 0)
        publish()
        return .queued()
    }

    func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error> {
        let (stream, continuation) = AsyncThrowingStream<RouteHistoryPage, any Error>.makeStream()
        let id = UUID()
        listeners[id] = (limit, continuation)
        continuation.onTermination = { _ in
            Task { @MainActor in self.listeners[id] = nil }
        }
        continuation.yield(page(limit: limit))
        return stream
    }

    func usage(for userID: String) async throws -> RouteHistoryUsage {
        RouteHistoryUsage(count: saved.count, sizeInBytes: Int64(saved.count) * 18_400)
    }

    func trim(to limit: Int, keeping id: UUID, for userID: String) async throws {
        guard limit > 0, choice == true, saved.contains(where: { $0.id == id }) else { return }
        // Newest first, so the oldest are at the end.
        let doomed = saved.reversed().filter { $0.id != id }.prefix(max(saved.count - limit, 0))
        guard !doomed.isEmpty else { return }
        let ids = Set(doomed.map(\.id))
        saved.removeAll { ids.contains($0.id) }
        publish()
    }

    func delete(id: UUID, for userID: String) async throws {
        saved.removeAll { $0.id == id }
        publish()
    }

    func deleteAll(for userID: String) async throws {
        saved = []
        publish()
    }

    private func page(limit: Int) -> RouteHistoryPage {
        RouteHistoryPage(entries: Array(saved.prefix(limit)), hasMore: saved.count > limit)
    }

    private func publish() {
        for listener in listeners.values {
            listener.continuation.yield(page(limit: listener.limit))
        }
    }

    /// Cycles through the three modes, a few hours apart.
    private static func entry(_ index: Int, now: Date) -> RouteHistoryEntry {
        let mode = TravelMode.allCases[index % TravelMode.allCases.count]
        let savedAt = now.addingTimeInterval(-Double(index) * 7 * 3_600 - 600)
        let shift = Double(index) * 0.001
        let start = GeoPoint(latitude: 50.4501 + shift, longitude: 30.5234)
        let middle = GeoPoint(latitude: 50.4547 + shift, longitude: 30.5290)
        let end = GeoPoint(latitude: 50.4590 + shift, longitude: 30.5200)
        let duration = TimeInterval(600 + index * 120)
        let arrival = savedAt.addingTimeInterval(duration)
        var legs: [TransitLeg] = []
        if mode == .transit {
            let change = savedAt.addingTimeInterval(duration / 3)
            legs = [
                TransitLeg(
                    kind: .walk, lineName: nil, headsign: nil, fromName: nil, toName: "Sample stop",
                    departure: savedAt, arrival: change, duration: duration / 3,
                    isRealTime: false, geometry: [start, middle]
                ),
                TransitLeg(
                    kind: .bus, lineName: "24", headsign: "Sample terminus", fromName: "Sample stop",
                    toName: nil, departure: change, arrival: arrival, duration: duration * 2 / 3,
                    isRealTime: false, geometry: [middle, end]
                ),
            ]
        }
        return RouteHistoryEntry(
            id: UUID(),
            savedAt: savedAt,
            destination: end,
            route: TravelRoute(
                mode: mode,
                geometry: [start, middle, end],
                duration: duration,
                distance: Double(900 + index * 350),
                legs: legs,
                departure: mode == .transit ? savedAt : nil,
                arrival: mode == .transit ? arrival : nil
            )
        )
    }
}
#endif
