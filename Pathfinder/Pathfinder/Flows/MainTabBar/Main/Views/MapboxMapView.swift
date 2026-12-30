//
//  MapboxMapView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreLocation
import MapboxMaps
import SwiftUI
import Turf

struct MapboxMapView: View {
    let destination: GeoPoint?
    let routeSegments: [RouteSegment]
    let showsUserLocation: Bool
    let cameraCommand: MapCameraCommand?
    let overlayInsets: SwiftUI.EdgeInsets
    let onCameraCommandApplied: (MapCameraCommand.ID) -> Void
    let onLongPress: (GeoPoint) -> Void
    let onVisibleBoundsChange: (OfflineMapBounds) -> Void
    let onCentreChange: (GeoPoint) -> Void
    let onUserMove: () -> Void
    /// The source that failed, `nil` for the style.
    let onLoadingFailure: (String?) -> Void
    let onSourceLoad: (String) -> Void
    let onStyleLoad: () -> Void

    @State private var viewport: Viewport = .styleDefault
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        MapReader { proxy in
            Map(viewport: $viewport) {
                // Added only when authorized: the puck would otherwise ask itself.
                if showsUserLocation {
                    Puck2D(bearing: .heading)
                        .showsAccuracyRing(true)
                }
                // Walking parts of a journey go first, so that rides lie on top.
                if !walks.isEmpty {
                    PolylineAnnotationGroup(walks) { segment in
                        PolylineAnnotation(lineCoordinates: segment.points.map(\.coordinate))
                            .lineColor(UIColor(resource: .brandDark))
                            .lineWidth(4)
                            .lineBorderColor(UIColor.white)
                            .lineBorderWidth(1)
                    }
                    // In line widths: dots, because the caps are round.
                    .lineDashArray([0.1, 1.8])
                    .lineCap(.round)
                    .slot(.middle)
                    .lineEmissiveStrength(1)
                    .lineOcclusionOpacity(0.8)
                }
                if !rides.isEmpty {
                    PolylineAnnotationGroup(rides) { segment in
                        PolylineAnnotation(lineCoordinates: segment.points.map(\.coordinate))
                            .lineColor(UIColor(resource: .brandDark))
                            .lineWidth(6)
                            .lineBorderColor(UIColor.white)
                            .lineBorderWidth(2)
                    }
                    .lineCap(.round)
                    .lineJoin(.round)
                    // Above the roads, below the labels.
                    .slot(.middle)
                    // Keeps the brand color under every light preset.
                    .lineEmissiveStrength(1)
                    // Stays visible behind the 3D buildings.
                    .lineOcclusionOpacity(0.8)
                }
                if let destination {
                    MapViewAnnotation(coordinate: destination.coordinate) {
                        DestinationPin()
                    }
                    .allowOverlap(true)
                    .allowOverlapWithPuck(true)
                    .allowHitTesting(false)
                    .variableAnchors([ViewAnnotationAnchorConfig(anchor: .bottom)])
                }
                LongPressInteraction { context in
                    guard context.isOnSurface else { return false }
                    onLongPress(GeoPoint(context.coordinate))
                    return true
                }
            }
            .mapStyle(MapConfiguration.style(isDark: colorScheme == .dark))
            // The logo and attribution keep their default bottom corners.
            .ornamentOptions(OrnamentOptions(
                scaleBar: ScaleBarViewOptions(visibility: .hidden),
                compass: CompassViewOptions(position: .topLeading)
            ))
            .additionalSafeAreaInsets(overlayInsets)
            .onCameraChanged { _ in
                guard let map = proxy.map else { return }
                onVisibleBoundsChange(Self.visibleBounds(of: map))
                onCentreChange(GeoPoint(map.cameraState.center))
            }
            .gestureHandlers(MapGestureHandlers(onBegin: { gesture in
                // A tap moves nothing.
                if gesture != .singleTap {
                    onUserMove()
                }
            }))
            // Single tiles, sprites and glyphs fail routinely. The error text is
            // never read: it can hold a URL with the access token.
            .onMapLoadingError { event in
                if event.type == .style {
                    onLoadingFailure(nil)
                } else if event.type == .source {
                    onLoadingFailure(event.sourceId)
                }
            }
            .onStyleLoaded { _ in onStyleLoad() }
            // A source can also fail after the style has loaded, and then only
            // its own data shows that it recovered.
            .onSourceDataLoaded { event in onSourceLoad(event.sourceId) }
        }
        .onChange(of: cameraCommand, initial: true) { _, command in
            guard let command else { return }
            withViewportAnimation(.default(maxDuration: 1)) {
                viewport = Self.viewport(for: command.target)
            }
            onCameraCommandApplied(command.id)
        }
    }

    private var walks: [RouteSegment] {
        routeSegments.filter { $0.style == .walk }
    }

    private var rides: [RouteSegment] {
        routeSegments.filter { $0.style == .solid }
    }

    private static func viewport(for target: MapCameraCommand.Target) -> Viewport {
        switch target {
        case .followUser:
            .followPuck(zoom: 15, bearing: .constant(0))
        case .center(let point, let zoom):
            .camera(center: point.coordinate, zoom: zoom, bearing: 0, pitch: 0)
        case .fit(let points):
            .overview(
                geometry: LineString(points.map(\.coordinate)),
                geometryPadding: SwiftUI.EdgeInsets(top: 48, leading: 48, bottom: 48, trailing: 72),
                maxZoom: 17
            )
        }
    }

    /// The area on screen as seen from above with north up, so that tilting or
    /// rotating the map does not inflate the download.
    private static func visibleBounds(of map: MapboxMap) -> OfflineMapBounds {
        let state = map.cameraState
        let bounds = map.coordinateBounds(for: CameraOptions(
            center: state.center,
            padding: state.padding,
            zoom: state.zoom,
            bearing: 0,
            pitch: 0
        ))
        return OfflineMapBounds(
            southWest: GeoPoint(bounds.southwest),
            northEast: GeoPoint(bounds.northeast)
        )
    }
}
