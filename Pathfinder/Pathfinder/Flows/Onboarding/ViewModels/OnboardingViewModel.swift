//
//  OnboardingViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics
import Foundation
import Observation

@Observable
final class OnboardingViewModel {
    private(set) var model: OnboardingModel
    private(set) var currentLeg: JourneyLeg?
    /// The leg that ends where `currentLeg` starts. It is kept to fade it out.
    private(set) var previousLeg: JourneyLeg?
    /// When the journey was paused, or `nil` while it is running.
    private(set) var pauseDate: Date?

    let map: StreetMap

    var title: String {
        model.title
    }

    @ObservationIgnored private let planner: RoutePlanner
    @ObservationIgnored private var randomNumberGenerator: any RandomNumberGenerator
    /// Routable area in map coordinates.
    @ObservationIgnored private var area: CGRect = .null
    @ObservationIgnored private var legCount = 0
    /// The latest layout reported while paused.
    @ObservationIgnored private var pendingViewport: JourneyViewport?

    init(
        model: OnboardingModel = OnboardingModel(title: String(localized: "Find the shortest path")),
        map: StreetMap = .city,
        randomNumberGenerator: any RandomNumberGenerator = SystemRandomNumberGenerator()
    ) {
        self.model = model
        self.map = map
        self.planner = RoutePlanner(map: map)
        self.randomNumberGenerator = randomNumberGenerator
    }

    /// Call when the layout changes. The current leg continues if it still fits.
    /// While paused the layout is only remembered, because iPadOS lays out a
    /// backgrounded app in other sizes to take snapshots.
    func updateViewport(_ viewport: JourneyViewport, at date: Date = .now) {
        guard pauseDate == nil else {
            pendingViewport = viewport
            return
        }
        let visible = viewport.routableArea.intersection(CGRect(origin: .zero, size: viewport.size))
        guard !visible.isEmpty,
              let transform = MapViewportTransform(mapSize: map.size, viewSize: viewport.size) else {
            area = .null
            currentLeg = nil
            previousLeg = nil
            return
        }
        area = transform.mapRect(visible)

        if let currentLeg, fits(currentLeg) {
            if let previousLeg, !fits(previousLeg) {
                self.previousLeg = nil
            }
            return
        }

        previousLeg = nil
        currentLeg = makeLeg(from: currentLeg?.route.nodes.last, at: date)
    }

    /// Freezes the journey. Repeated calls keep the first pause date.
    func pause(at date: Date = .now) {
        guard pauseDate == nil else { return }
        pauseDate = date
    }

    /// Continues from the point where the journey was paused.
    func resume(at date: Date = .now) {
        guard let pauseDate else { return }
        let pausedDuration = max(date.timeIntervalSince(pauseDate), 0)
        currentLeg = currentLeg?.delayed(by: pausedDuration)
        previousLeg = previousLeg?.delayed(by: pausedDuration)
        self.pauseDate = nil

        if let viewport = pendingViewport {
            pendingViewport = nil
            updateViewport(viewport, at: date)
        }
    }

    /// Starts the next leg at the destination of the current one.
    func advance(at date: Date = .now) {
        guard pauseDate == nil, let finished = currentLeg else { return }
        let next = makeLeg(from: finished.route.nodes.last, at: date)
        // A leg that starts elsewhere must not leave the old one behind.
        previousLeg = next?.route.nodes.first == finished.route.nodes.last ? finished : nil
        currentLeg = next
    }

    private func fits(_ leg: JourneyLeg) -> Bool {
        leg.route.points.allSatisfy { area.contains($0) }
    }

    private func makeLeg(from preferredStart: Int?, at date: Date) -> JourneyLeg? {
        guard let route = makeRoute(from: preferredStart) else { return nil }
        legCount += 1
        return JourneyLeg(id: legCount, route: route, startDate: date)
    }

    private func makeRoute(from preferredStart: Int?) -> Route? {
        let minimumDistance = min(area.width, area.height) * 0.6

        if let preferredStart,
           let route = planner.randomRoute(
               from: preferredStart, within: area,
               minimumDistance: minimumDistance, using: &randomNumberGenerator
           ) {
            return route
        }

        let starts = planner.waypoints(in: area).shuffled(using: &randomNumberGenerator)
        for start in starts {
            if let route = planner.randomRoute(
                from: start, within: area,
                minimumDistance: minimumDistance, using: &randomNumberGenerator
            ) {
                return route
            }
        }
        return nil
    }
}
