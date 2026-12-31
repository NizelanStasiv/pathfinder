//
//  AccountView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct AccountView: View {
    @State private var viewModel: AccountViewModel
    @State private var isConfirmingDeletion = false
    @State private var isShowingSubscription = false
    @State private var isConfirmingHistoryDeletion = false
    @State private var containerSize: CGSize = .zero
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let onSignedOut: () -> Void
    private let onLogin: () -> Void

    init(
        viewModel: AccountViewModel = AccountViewModel(),
        onSignedOut: @escaping () -> Void = {},
        onLogin: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSignedOut = onSignedOut
        self.onLogin = onLogin
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if viewModel.user == nil {
                        guestContent
                    } else {
                        signedInContent
                    }
                }
                // Keeps the content from stretching across an iPad.
                .frame(maxWidth: usesTwoColumns ? 960 : 560)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The scroll view's size does not depend on the number of columns.
            .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
            .background(Color(.systemGroupedBackground))
            // The container makes the identifier discoverable and keeps
            // any child elements visible to VoiceOver and UI tests.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("accountScreen")
            .navigationTitle(viewModel.title)
            // The title takes the bar row, without an empty row above it.
            .toolbarTitleDisplayMode(.inlineLarge)
            .alert(String(localized: "Delete account?"), isPresented: $isConfirmingDeletion) {
                Button(String(localized: "Delete account"), role: .destructive, action: deleteAccount)
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "Your account and saved data will be deleted permanently."))
            }
            .alert(String(localized: "Delete saved paths?"), isPresented: $isConfirmingHistoryDeletion) {
                Button(String(localized: "Delete saved paths"), role: .destructive, action: deleteHistory)
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(viewModel.historyDeletionMessage)
            }
        }
        .alert(
            viewModel.failure?.title ?? "",
            isPresented: isShowingError,
            presenting: viewModel.failure
        ) { _ in
            Button(String(localized: "OK"), role: .cancel) {}
        } message: { failure in
            Text(failure.message)
        }
        .subscriptionSheet(
            isPresented: $isShowingSubscription,
            makeViewModel: { viewModel.makeSubscriptionViewModel() },
            onLogin: onLogin
        )
        .onAppear {
            viewModel.refresh()
        }
        .task {
            await viewModel.loadHistoryUsage()
        }
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.failure != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }

    /// Large text needs the whole width for each card.
    nonisolated static func usesTwoColumns(containerSize: CGSize, dynamicTypeSize: DynamicTypeSize) -> Bool {
        containerSize.isWideWindow && !dynamicTypeSize.isAccessibilitySize
    }

    private var usesTwoColumns: Bool {
        Self.usesTwoColumns(containerSize: containerSize, dynamicTypeSize: dynamicTypeSize)
    }

    /// Side by side or stacked. The first column keeps its identity, while the
    /// history card moves between it and the second one.
    private var columnsLayout: AnyLayout {
        usesTwoColumns
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
            : AnyLayout(VStackLayout(spacing: 24))
    }

    private var guestContent: some View {
        columnsLayout {
            VStack(spacing: 24) {
                Text(String(localized: "Sign in to look back at the history of your paths."))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Log in or sign up"), action: onLogin)
                    .buttonStyle(OnboardingButtonStyle(prominence: .primary))
                    .accessibilityIdentifier("accountLoginButton")
                premiumCard
                if !usesTwoColumns {
                    historyCard
                }
            }
            .frame(maxWidth: .infinity)
            // VoiceOver finishes one column before the next.
            .accessibilityElement(children: .contain)
            if usesTwoColumns {
                historyCard
                    .accessibilityElement(children: .contain)
            }
        }
    }

    private var signedInContent: some View {
        columnsLayout {
            VStack(spacing: 24) {
                AccountProfileCard(
                    displayName: viewModel.displayName,
                    email: viewModel.email,
                    initials: viewModel.initials
                )
                // No sheet while a deletion may still have a failure to show.
                premiumCard
                    .disabled(viewModel.isDeletingAccount || viewModel.isDeletingHistory)
                if !usesTwoColumns {
                    signedInHistoryCard
                }
                VStack(spacing: 12) {
                    Button(String(localized: "Sign out"), action: signOut)
                        .buttonStyle(OnboardingButtonStyle(prominence: .secondary))
                        .accessibilityIdentifier("accountSignOutButton")
                    deleteButton
                }
                .disabled(viewModel.isDeletingAccount || viewModel.isDeletingHistory)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            if usesTwoColumns {
                signedInHistoryCard
                    .accessibilityElement(children: .contain)
            }
        }
    }

    private var signedInHistoryCard: some View {
        historyCard
            .disabled(viewModel.isDeletingAccount)
    }

    private var premiumCard: some View {
        AccountPremiumCard(isSubscribed: viewModel.isSubscribed) {
            isShowingSubscription = true
        }
    }

    private var historyCard: some View {
        AccountHistoryCard(
            isAvailable: viewModel.user != nil,
            isSaving: Binding(
                get: { viewModel.isSavingHistory },
                set: { viewModel.setSavingHistory($0) }
            ),
            usage: viewModel.historyUsageText,
            canDelete: viewModel.canDeleteHistory,
            isDeleting: viewModel.isDeletingHistory,
            onDelete: { isConfirmingHistoryDeletion = true }
        )
    }

    private var deleteButton: some View {
        Button {
            isConfirmingDeletion = true
        } label: {
            Text(String(localized: "Delete account"))
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .opacity(viewModel.isDeletingAccount ? 0 : 1)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .accessibilityLabel(String(localized: "Delete account"))
        .accessibilityValue(viewModel.isDeletingAccount ? String(localized: "In progress") : "")
        .accessibilityIdentifier("accountDeleteButton")
        // Over the button, so that the disabled state does not dim it.
        .overlay {
            if viewModel.isDeletingAccount {
                ProgressView()
                    .accessibilityHidden(true)
            }
        }
    }

    private func signOut() {
        if viewModel.signOut() {
            onSignedOut()
        }
    }

    private func deleteHistory() {
        Task {
            if await viewModel.deleteHistory() {
                announce(String(localized: "Saved paths deleted. \(viewModel.historyUsageText)"))
            }
        }
    }

    private func deleteAccount() {
        Task {
            // The user stays on this tab, which now shows the guest content.
            if await viewModel.deleteAccount() {
                announce(String(localized: "Account deleted"))
            }
        }
    }

    /// High priority, so that the change of the screen does not cut it off.
    private func announce(_ message: String) {
        var announcement = AttributedString(message)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

#Preview("Guest") {
    AccountView()
}

#if DEBUG
private struct SignedInPreviewService: AuthenticationServicing {
    var currentUser: AuthenticatedUser? {
        AuthenticatedUser(
            id: "preview",
            displayName: "Alex Morgan",
            email: "alex@example.com",
            photoURL: nil,
            createdAt: nil
        )
    }

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        throw AuthenticationError.notConfigured
    }

    func signOut() throws {}
    func deleteAccount() async throws {}
    func recordActivity() {}
    func handle(_ url: URL) -> Bool { false }
}

#Preview("Signed in") {
    AccountView(viewModel: AccountViewModel(authenticationService: SignedInPreviewService()))
}
#endif
