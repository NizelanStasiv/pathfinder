//
//  SubscriptionSheet.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

extension View {
    /// Shows the subscription screen. When a guest asks to sign in there,
    /// `onLogin` is called once the sheet is gone.
    func subscriptionSheet(
        isPresented: Binding<Bool>,
        makeViewModel: @escaping () -> SubscriptionViewModel,
        onLogin: @escaping () -> Void
    ) -> some View {
        modifier(SubscriptionSheet(isPresented: isPresented, makeViewModel: makeViewModel, onLogin: onLogin))
    }
}

private struct SubscriptionSheet: ViewModifier {
    @Binding var isPresented: Bool
    let makeViewModel: () -> SubscriptionViewModel
    let onLogin: () -> Void
    /// Sign-in starts once the sheet is gone.
    @State var isLoginPending = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: startPendingLogin) {
            SubscriptionView(
                viewModel: makeViewModel(),
                onLoginRequested: { isLoginPending = true }
            )
        }
    }

    private func startPendingLogin() {
        guard isLoginPending else { return }
        isLoginPending = false
        onLogin()
    }
}
