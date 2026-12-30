//
//  AccountPremiumCard.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Opens the subscription screen, and says whether the plan is active.
struct AccountPremiumCard: View {
    let isSubscribed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Pathfinder Pro"))
                        .font(.headline)
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSubscribed ? "checkmark.seal.fill" : "chevron.forward")
                    .foregroundStyle(.brand)
                    .accessibilityHidden(true)
            }
            .padding(24)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("accountPremiumCard")
    }

    private var caption: String {
        isSubscribed
            ? String(localized: "Your plan is active.")
            : String(localized: "See what the test subscription gives you.")
    }
}

#Preview {
    AccountPremiumCard(isSubscribed: false, action: {})
        .padding()
}
