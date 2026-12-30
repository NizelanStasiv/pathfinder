//
//  CoreLocationProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreLocation
import Foundation

/// `LocationProviding` on top of `CLLocationManager`.
/// The manager is created on the main actor, so its callbacks arrive there.
final class CoreLocationProvider: NSObject, LocationProviding {
    private let manager = CLLocationManager()
    private var continuations: [UUID: AsyncStream<LocationSnapshot>.Continuation] = [:]
    private var latestLocation: GeoPoint?

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        manager.delegate = self
    }

    func updates() -> AsyncStream<LocationSnapshot> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: LocationSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.removeConsumer(id) }
        }
        continuation.yield(snapshot)
        startUpdatingIfPossible()
        return stream
    }

    func requestAuthorization() {
        guard manager.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    private var authorization: LocationAuthorization {
        switch manager.authorizationStatus {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .authorizedAlways, .authorizedWhenInUse: .authorized
        case .denied: .denied
        @unknown default: .denied
        }
    }

    private var snapshot: LocationSnapshot {
        let authorization = authorization
        return LocationSnapshot(
            authorization: authorization,
            isAccuracyReduced: authorization == .authorized && manager.accuracyAuthorization == .reducedAccuracy,
            location: authorization == .authorized ? latestLocation : nil
        )
    }

    private func publish() {
        let snapshot = snapshot
        continuations.values.forEach { $0.yield(snapshot) }
    }

    private func startUpdatingIfPossible() {
        guard !continuations.isEmpty, authorization == .authorized else { return }
        manager.startUpdatingLocation()
    }

    private func removeConsumer(_ id: UUID) {
        continuations[id] = nil
        if continuations.isEmpty {
            manager.stopUpdatingLocation()
            // Without updates the fix goes stale.
            latestLocation = nil
        }
    }

    private func authorizationDidChange() {
        if authorization == .authorized {
            startUpdatingIfPossible()
        } else {
            latestLocation = nil
            manager.stopUpdatingLocation()
        }
        publish()
    }

    private func didUpdate(_ point: GeoPoint) {
        latestLocation = point
        publish()
    }
}

extension CoreLocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { authorizationDidChange() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // A negative accuracy marks an invalid fix.
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        let point = GeoPoint(location.coordinate)
        MainActor.assumeIsolated { didUpdate(point) }
    }

    /// Failures such as `locationUnknown` are transient: updates continue.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
