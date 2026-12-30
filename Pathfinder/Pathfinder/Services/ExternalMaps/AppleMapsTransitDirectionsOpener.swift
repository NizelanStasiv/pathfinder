//
//  AppleMapsTransitDirectionsOpener.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreLocation
import MapKit

struct AppleMapsTransitDirectionsOpener: TransitDirectionsOpening {
    func openTransitDirections(to destination: GeoPoint) {
        let item = MKMapItem(
            location: CLLocation(latitude: destination.latitude, longitude: destination.longitude),
            address: nil
        )
        item.name = String(localized: "Destination")
        MKMapItem.openMaps(
            with: [.forCurrentLocation(), item],
            launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeTransit]
        )
    }
}
