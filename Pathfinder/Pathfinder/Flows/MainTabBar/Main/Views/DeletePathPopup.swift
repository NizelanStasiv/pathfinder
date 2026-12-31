//
//  DeletePathPopup.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Confirms the deletion of one path. A system alert cannot hold a checkbox.
struct DeletePathPopup: View {
    @Binding var isDontAskAgainChecked: Bool
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        GeometryReader { proxy in
            BoundedScrollView(maxHeight: max(proxy.size.height - 32, 0)) {
                card
            }
            .frame(maxWidth: 340)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("historyDeletePopup")
        .accessibilityAction(.escape, onCancel)
    }

    private var card: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Text(String(localized: "Delete this path?"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(String(localized: "It will be removed from your history. This cannot be undone."))
                    .font(.subheadline)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            checkbox
            VStack(spacing: 8) {
                Button(role: .destructive, action: onDelete) {
                    Text(String(localized: "Delete"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .accessibilityIdentifier("historyDeleteConfirm")
                Button(role: .cancel, action: onCancel) {
                    Text(String(localized: "Cancel"))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("historyDeleteCancel")
            }
        }
        .padding(24)
    }

    private var checkbox: some View {
        let title = String(localized: "Don't ask again")
        return Button {
            isDontAskAgainChecked.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isDontAskAgainChecked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                Text(title)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(title, isOn: $isDontAskAgainChecked)
                .accessibilityIdentifier("historyDontAskAgainCheckbox")
        }
    }
}

#Preview {
    DeletePathPopup(isDontAskAgainChecked: .constant(false), onDelete: {}, onCancel: {})
}
