//
//  SubscriptionView.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// The test subscription, shown as a sheet.
struct SubscriptionView: View {
    @State private var viewModel: SubscriptionViewModel
    @Environment(\.dismiss) private var dismiss

    private let onLoginRequested: () -> Void

    /// `onLoginRequested` is called just before the screen dismisses itself. Start
    /// the sign-in once the sheet is gone.
    init(
        viewModel: SubscriptionViewModel = SubscriptionViewModel(),
        onLoginRequested: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onLoginRequested = onLoginRequested
    }

    var body: some View {
        NavigationStack {
            content
                .background { SubscriptionBackground() }
                // The container makes the identifier discoverable and keeps
                // any child elements visible to VoiceOver and UI tests.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("subscriptionScreen")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "Close"), systemImage: "xmark") {
                            dismiss()
                        }
                        .disabled(viewModel.isWorking)
                        .accessibilityIdentifier("subscriptionCloseButton")
                    }
                }
                .navigationDestination(for: LegalDocument.self) { document in
                    LegalDocumentView(document: document)
                }
        }
        .interactiveDismissDisabled(viewModel.isWorking)
        .alert(
            alertTitle,
            isPresented: isShowingPrompt,
            presenting: viewModel.prompt
        ) { prompt in
            alertActions(for: prompt)
        } message: { prompt in
            Text(alertMessage(for: prompt))
        }
        .onChange(of: viewModel.isSubscribed) { _, isSubscribed in
            if isSubscribed {
                AccessibilityNotification.Announcement(String(localized: "Pathfinder Pro is active")).post()
            }
        }
        .onChange(of: viewModel.endedSubscriptionCount) {
            AccessibilityNotification.Announcement(String(localized: "Pathfinder Pro has ended")).post()
        }
    }

    /// The legal links sit at the bottom of the screen, with the price and the
    /// buttons directly above them. The free height goes equally into the two
    /// gaps above the price, up to their limit, and the rest stays above the
    /// headline. Everything scrolls only when it does not fit.
    private var content: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    headline
                    sectionGap
                    benefits
                    sectionGap
                    purchaseSection
                    legalLinks
                        .padding(.top, 8)
                }
                // Keeps the content from stretching across an iPad.
                .frame(maxWidth: 560)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Stretches with the free height, but not so far that a tall screen pulls
    /// the sections apart.
    private var sectionGap: some View {
        Color.clear
            .frame(minHeight: 24, maxHeight: 64)
    }

    private var headline: some View {
        VStack(spacing: 12) {
            Text(viewModel.title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(viewModel.description)
                .accessibilityIdentifier("subscriptionDescription")
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(viewModel.benefits) { benefit in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: benefit.systemImage)
                        .foregroundStyle(.brand)
                        .frame(minWidth: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(benefit.title)
                            .font(.headline)
                        Text(benefit.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("subscriptionBenefit-\(benefit.id)")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private var purchaseSection: some View {
        VStack(spacing: 12) {
            Text(viewModel.priceText)
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("subscriptionPrice")
            if viewModel.isSubscribed {
                activeState
                actionButton(
                    .endSubscription,
                    title: String(localized: "Cancel subscription"),
                    prominence: .secondary,
                    action: viewModel.requestEndSubscription
                )
                .accessibilityIdentifier("subscriptionCancelButton")
            } else {
                actionButton(
                    .purchase,
                    title: String(localized: "Subscribe"),
                    prominence: .primary,
                    action: viewModel.requestPurchase
                )
                .accessibilityIdentifier("subscriptionPurchaseButton")
                actionButton(
                    .restore,
                    title: String(localized: "Restore purchase"),
                    prominence: .secondary,
                    action: viewModel.requestRestore
                )
                .accessibilityIdentifier("subscriptionRestoreButton")
            }
        }
    }

    private var activeState: some View {
        Label(String(localized: "Pathfinder Pro is active"), systemImage: "checkmark.seal.fill")
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.regularMaterial, in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("subscriptionActiveState")
    }

    private func actionButton(
        _ kind: SubscriptionAction,
        title: String,
        prominence: OnboardingButtonStyle.Prominence,
        action: @escaping () -> Void
    ) -> some View {
        let isLoading = viewModel.workingAction == kind

        return Button(action: action) {
            Text(title)
                .opacity(isLoading ? 0 : 1)
        }
        .buttonStyle(OnboardingButtonStyle(prominence: prominence))
        .disabled(viewModel.isWorking)
        // Over the button, so that the disabled state does not dim it.
        .overlay {
            if isLoading {
                ProgressView()
                    .tint(prominence == .primary ? .white : Color(.brandDark))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(isLoading ? String(localized: "In progress") : "")
    }

    /// Side by side, or stacked when large text does not fit.
    private var legalLinks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) {
                legalLink(.privacyPolicy, identifier: "subscriptionPrivacyLink")
                legalLink(.termsOfUse, identifier: "subscriptionTermsLink")
            }
            VStack(spacing: 4) {
                legalLink(.privacyPolicy, identifier: "subscriptionPrivacyLink")
                legalLink(.termsOfUse, identifier: "subscriptionTermsLink")
            }
        }
        .disabled(viewModel.isWorking)
    }

    private func legalLink(_ document: LegalDocument, identifier: String) -> some View {
        NavigationLink(value: document) {
            Text(document.title)
                .font(.footnote)
                .underline()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var alertTitle: String {
        switch viewModel.prompt {
        case .confirmation(.endSubscription):
            String(localized: "Cancel subscription?")
        case .confirmation:
            String(localized: "Test subscription")
        case .notice(let notice):
            notice.title
        case nil:
            ""
        }
    }

    private var isShowingPrompt: Binding<Bool> {
        Binding(
            get: { viewModel.prompt != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissPrompt()
                }
            }
        )
    }

    @ViewBuilder
    private func alertActions(for prompt: SubscriptionPrompt) -> some View {
        switch prompt {
        case .confirmation(.endSubscription):
            Button(String(localized: "Cancel subscription"), role: .destructive) {
                Task {
                    await viewModel.confirm(.endSubscription)
                }
            }
            // Not "Cancel", which could mean the subscription.
            Button(String(localized: "Keep Pro"), role: .cancel) {}
        case .confirmation(let action):
            if viewModel.isGuest {
                Button(String(localized: "Log in or sign up")) {
                    onLoginRequested()
                    dismiss()
                }
            } else {
                Button(String(localized: "Continue")) {
                    Task {
                        await viewModel.confirm(action)
                    }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        case .notice:
            Button(String(localized: "OK"), role: .cancel) {}
        }
    }

    private func alertMessage(for prompt: SubscriptionPrompt) -> String {
        switch prompt {
        case .confirmation(.endSubscription):
            String(localized: """
                This is a test subscription, so there is nothing to refund. Without Pro, your history shows \
                the newest \(PremiumStatus.freeHistoryLimit) paths, and older ones stay saved but hidden. Public \
                transport routes cover only \(FreeTransitCity.kyiv.name) and \(FreeTransitCity.newYork.name).
                """)
        case .confirmation:
            viewModel.isGuest
                ? String(localized: "This is not a real purchase. No money will be charged, now or monthly. Sign in to continue.")
                : String(localized: "This is not a real purchase. No money will be charged, now or monthly.")
        case .notice(let notice):
            notice.message
        }
    }
}

#Preview {
    SubscriptionView()
}
