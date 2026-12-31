//
//  TransitSummaryView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// The part of the route panel that only public transport has.
struct TransitSummaryView: View {
    let route: TravelRoute
    let onRetry: () -> Void
    let onOpenInAppleMaps: () -> Void
    /// A saved journey, whose times are not current.
    var isSaved = false

    @State private var isExpanded = false

    var body: some View {
        // Only the texts about "now" change. Nothing is requested again.
        TimelineView(.everyMinute) { _ in
            content(TransitPresentation(route: route, now: .now))
        }
    }

    private func content(_ transit: TransitPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            timing(transit)
            if !transit.legs.isEmpty {
                legSequence(transit)
            }
            if isSaved {
                note(String(localized: "Times are from when the path was saved."))
            } else if transit.isTimetableOnly {
                note(String(localized: "Times are from the timetable."))
            }
            if !transit.legs.isEmpty {
                Button(isExpanded ? String(localized: "Hide details") : String(localized: "Show details")) {
                    isExpanded.toggle()
                }
                .buttonStyle(.bordered)
            }
            if isExpanded {
                ForEach(transit.legs) { leg in
                    details(of: leg)
                }
            }
            Button(String(localized: "Open in Apple Maps"), systemImage: "map", action: onOpenInAppleMaps)
                .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private func timing(_ transit: TransitPresentation) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let times = transit.times {
                Text(times)
                    .font(.headline)
            }
            // How long ago it was saved says nothing about departures now.
            switch isSaved ? nil : transit.departure {
            case .later(let wait):
                Label(String(localized: "Leaves in \(wait)"), systemImage: "clock")
                    .font(.subheadline.bold())
            case .now:
                Text(String(localized: "Leaves now"))
                    .font(.subheadline)
            case .passed:
                Text(String(localized: "This departure has passed."))
                    .font(.subheadline)
                Button(String(localized: "Retry"), action: onRetry)
                    .buttonStyle(.bordered)
            case nil:
                EmptyView()
            }
            if let transfers = transit.transfers {
                note(transfers)
            }
            if isSaved {
                Button(String(localized: "Find current departures"), action: onRetry)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("findCurrentDeparturesButton")
            }
        }
    }

    /// One row, scrolled sideways, so that it stays small with many legs.
    private func legSequence(_ transit: TransitPresentation) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(transit.legs) { leg in
                    if leg.id > 0 {
                        Image(systemName: "chevron.compact.right")
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        icons(of: leg)
                        // Never truncated: a long name makes the row scroll further.
                        Text(leg.shortTitle)
                            .lineLimit(1)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(transit.accessibilitySummary)
    }

    private func details(of leg: TransitPresentation.Leg) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icons(of: leg)
                .frame(minWidth: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.title)
                    .font(.subheadline.bold())
                if let headsign = leg.headsign {
                    note(headsign)
                }
                note(leg.stops)
                note(leg.times)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func icons(of leg: TransitPresentation.Leg) -> some View {
        HStack(spacing: 1) {
            ForEach(leg.systemImages, id: \.self) { name in
                Image(systemName: name)
            }
        }
        .accessibilityHidden(true)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
