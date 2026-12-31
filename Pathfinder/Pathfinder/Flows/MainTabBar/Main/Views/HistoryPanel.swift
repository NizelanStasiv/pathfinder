//
//  HistoryPanel.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// The dropdown with the saved paths. As tall as its content up to `maxHeight`.
struct HistoryPanel: View {
    let entries: [RouteHistoryEntry]
    let hasError: Bool
    let isRetrying: Bool
    let maxHeight: CGFloat
    let onSelect: (RouteHistoryEntry) -> Void
    let onDelete: (RouteHistoryEntry) -> Void
    let onReachEnd: () -> Void
    let onRetry: () -> Void
    /// The visible limit that hides older paths, `nil` while none are hidden.
    var hiddenBeyond: Int?
    var onShowSubscription: () -> Void = {}
    var maxWidth: CGFloat = 560

    @State private var errorHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if hasError {
                error
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { errorHeight = $0 }
            }
            if !entries.isEmpty {
                list
            }
        }
        .frame(maxWidth: maxWidth)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private var list: some View {
        BoundedScrollView(maxHeight: max(maxHeight - (hasError ? errorHeight : 0), 0)) {
            // Not lazy, so that the height of the content is exact.
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id {
                        Divider()
                    }
                    row(entry)
                }
                if let hiddenBeyond {
                    Divider()
                    hiddenFooter(limit: hiddenBeyond)
                }
            }
        }
        .swipeActionsContainer()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("historyList")
    }

    private func row(_ entry: RouteHistoryEntry) -> some View {
        Button {
            onSelect(entry)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.route.mode.systemImage)
                    .font(.title3)
                    .frame(minWidth: 32)
                    .accessibilityLabel(entry.route.mode.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(RouteFormatting.savedDate(entry.savedAt))
                        .font(.subheadline.bold())
                    Text(details(of: entry.route))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Not a destructive role: the row stays until the deletion is confirmed.
            Button(String(localized: "Delete"), systemImage: "trash") {
                onDelete(entry)
            }
            .tint(.red)
            .accessibilityIdentifier("historyDeleteButton")
        }
        .accessibilityAction(named: String(localized: "Delete")) { onDelete(entry) }
        .accessibilityIdentifier("historyRow")
        .onScrollVisibilityChange(threshold: 0.5) { isVisible in
            if isVisible, entry.id == entries.last?.id {
                onReachEnd()
            }
        }
    }

    /// Pro is offered only where it would show more.
    private func hiddenFooter(limit: Int) -> some View {
        let offersPro = limit < PremiumStatus.proHistoryLimit
        return VStack(alignment: .leading, spacing: 8) {
            Text(offersPro
                ? String(localized: "Older paths are hidden. Pathfinder Pro shows up to \(PremiumStatus.proHistoryLimit).")
                : String(localized: "Only the newest \(limit) paths are shown."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("historyHiddenMessage")
            if offersPro {
                Button(action: onShowSubscription) {
                    Text(String(localized: "See Pathfinder Pro"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("historyProButton")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func details(of route: TravelRoute) -> String {
        let time = RouteFormatting.travelTime(route.duration)
        guard let distance = route.distance else { return time }
        return "\(time) \u{00B7} \(RouteFormatting.distance(distance))"
    }

    private var error: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(String(localized: "Couldn't update your history."), systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Button(String(localized: "Retry"), action: onRetry)
                .buttonStyle(.bordered)
                .disabled(isRetrying)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
