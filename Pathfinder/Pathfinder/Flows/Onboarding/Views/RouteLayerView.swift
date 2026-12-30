//
//  RouteLayerView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Draws the journey over the map. Paths are built once per leg and size;
/// each animation frame only trims them.
struct RouteLayerView: View {
    private struct LegShape {
        let leg: JourneyLeg
        let path: Path
        let start: CGPoint
        let destination: CGPoint
        /// Equal slices of `path`, so that each one can have its own color.
        let pieces: [Path]

        init?(leg: JourneyLeg?, transform: MapViewportTransform) {
            guard let leg else { return nil }
            let points = leg.route.points.map(transform.viewPoint)
            guard let start = points.first, let destination = points.last else { return nil }
            self.leg = leg
            let path = RoutePathBuilder.path(through: points, cornerRadius: 12 * transform.scale)
            let count = RouteGradient.pieceCount(forLength: leg.route.length * transform.scale)
            self.path = path
            self.pieces = (0..<count).map {
                path.trimmedPath(from: Double($0) / Double(count), to: Double($0 + 1) / Double(count))
            }
            self.start = start
            self.destination = destination
        }
    }

    private let current: LegShape?
    private let previous: LegShape?
    private let isAnimated: Bool
    private let pauseDate: Date?

    init(
        currentLeg: JourneyLeg?,
        previousLeg: JourneyLeg?,
        transform: MapViewportTransform?,
        isAnimated: Bool,
        pauseDate: Date?
    ) {
        current = transform.flatMap { LegShape(leg: currentLeg, transform: $0) }
        previous = transform.flatMap { LegShape(leg: previousLeg, transform: $0) }
        self.isAnimated = isAnimated
        self.pauseDate = pauseDate
    }

    var body: some View {
        if isAnimated {
            TimelineView(.animation(paused: pauseDate != nil)) { timeline in
                canvas(at: pauseDate ?? timeline.date)
            }
        } else {
            canvas(at: nil)
        }
    }

    /// A `nil` date draws the completed route without motion, with the user at
    /// its start so that the destination stays visible.
    private func canvas(at date: Date?) -> some View {
        Canvas { context, _ in
            guard let current else { return }
            let progress = date.map { current.leg.travelProgress(at: $0) } ?? 1
            let erasure = date.map { current.leg.previousLegErasure(at: $0) } ?? 1

            if let previous, erasure < 1 {
                var fading = context
                fading.opacity = 1 - erasure
                // Faded as one group, or the overlapping pieces would show as dots.
                fading.drawLayer { layer in
                    layer.opacity = 1
                    drawRoute(previous, from: erasure, to: 1, in: layer)
                    drawStart(at: previous.start, progress: 1, in: layer)
                }
            }

            let travelled = current.path.trimmedPath(from: 0, to: progress)
            if progress > 0 {
                drawRoute(current, from: 0, to: progress, in: context)
            }
            // Above the line, so that the end of the route does not cover it.
            var destination = context
            destination.opacity = min(erasure * 2, 1)
            drawDestination(at: current.destination, in: destination)
            drawStart(at: current.start, progress: progress, in: context)

            // The dot is taken from the drawn path, so it is always at its head.
            let head = date != nil && progress > 0 ? travelled.currentPoint : nil
            drawUser(at: head ?? current.start, in: context)
        }
    }

    /// Strokes the part of the route between two positions, over one continuous
    /// white casing. `end` is also the travel progress that sets the colors.
    private func drawRoute(_ shape: LegShape, from start: Double, to end: Double, in context: GraphicsContext) {
        context.stroke(shape.path.trimmedPath(from: start, to: end), with: .color(.white), style: lineStyle(width: 10))

        let count = shape.pieces.count
        for (index, piece) in shape.pieces.enumerated() {
            let lower = Double(index) / Double(count)
            let upper = Double(index + 1) / Double(count)
            guard upper > start, lower < end else { continue }
            // Only the pieces cut by either end are trimmed again.
            let isWhole = lower >= start && upper <= end
            let visible = isWhole ? piece : shape.path.trimmedPath(from: max(lower, start), to: min(upper, end))
            // The first piece has the color of the start, the last one of the end.
            let position = upper >= end ? end : Double(index) / Double(max(count - 1, 1))
            context.stroke(visible, with: .color(routeColor(at: position, progress: end)), style: lineStyle(width: 5.5))
        }
    }

    private func lineStyle(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func routeColor(at position: Double, progress: Double) -> Color {
        Color(.brandLight).mix(
            with: Color(.brandDark),
            by: RouteGradient.darkness(at: position, progress: progress),
            in: .device
        )
    }

    private func drawStart(at point: CGPoint, progress: Double, in context: GraphicsContext) {
        context.fill(circle(at: point, radius: 7), with: .color(routeColor(at: 0, progress: progress)))
        context.fill(circle(at: point, radius: 3.5), with: .color(.white))
    }

    private func drawDestination(at point: CGPoint, in context: GraphicsContext) {
        context.fill(circle(at: point, radius: 13), with: .color(.white))
        context.fill(circle(at: point, radius: 10), with: .color(OnboardingPalette.ink))
        context.fill(circle(at: point, radius: 4), with: .color(.white))
    }

    private func drawUser(at point: CGPoint, in context: GraphicsContext) {
        context.fill(circle(at: point, radius: 19), with: .color(Color(.brandLight).opacity(0.18)))
        context.fill(circle(at: point, radius: 10), with: .color(.white))
        context.fill(circle(at: point, radius: 7), with: .color(Color(.brandLight)))
    }

    private func circle(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
