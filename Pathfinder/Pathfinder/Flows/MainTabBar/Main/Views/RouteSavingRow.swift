//
//  RouteSavingRow.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Under the route summary: the question about saving, or a failed save.
struct RouteSavingRow: View {
    let isOfferVisible: Bool
    let hasFailed: Bool
    /// `false` when trying again cannot help.
    var canRetry = true
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onRetry: () -> Void

    var body: some View {
        if isOfferVisible {
            offer
        } else if hasFailed {
            failure
        }
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.offerMessage)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            // Stacked where large text does not fit side by side.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { offerButtons }
                VStack(alignment: .leading, spacing: 8) { offerButtons }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("historyOffer")
    }

    @ViewBuilder
    private var offerButtons: some View {
        Button(String(localized: "Save paths"), action: onAccept)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("historyOfferAccept")
        Button(String(localized: "Not now"), action: onDecline)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("historyOfferDecline")
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.failureMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("historySaveFailed")
            if canRetry {
                Button(action: onRetry) {
                    Text(String(localized: "Try again"))
                        .font(.footnote.bold())
                        // Inside the label, so that the whole height takes taps.
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("historySaveRetry")
            }
        }
    }

    static var offerMessage: String {
        String(localized: "Save your paths to your account?")
    }

    static var failureMessage: String {
        String(localized: "This path wasn't saved to your history.")
    }
}

#Preview {
    RouteSavingRow(isOfferVisible: true, hasFailed: false, onAccept: {}, onDecline: {}, onRetry: {})
        .padding()
}
