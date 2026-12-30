//
//  AccountProfileCard.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Who is signed in: an avatar with initials, the name and the email.
struct AccountProfileCard: View {
    @ScaledMetric(relativeTo: .title2) private var avatarSize: CGFloat = 72

    let displayName: String
    let email: String?
    let initials: String?

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let initials {
                    Text(initials)
                } else {
                    Image(systemName: "person.fill")
                }
            }
            .font(.title2.bold())
            .foregroundStyle(.white)
            .frame(width: avatarSize, height: avatarSize)
            .background(.brand, in: Circle())
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(displayName)
                    .font(.title3.bold())
                if let email {
                    Text(email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}
