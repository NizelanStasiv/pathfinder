//
//  AuthenticationView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct AuthenticationView: View {
    @State private var viewModel: AuthenticationViewModel
    @State private var headlineFrame: CGRect = .zero
    @State private var buttonsFrame: CGRect = .zero
    @ScaledMetric(relativeTo: .headline) private var backButtonSize: CGFloat = 44

    private let onSignedIn: () -> Void
    private let onBack: () -> Void

    init(
        viewModel: AuthenticationViewModel = AuthenticationViewModel(),
        onSignedIn: @escaping () -> Void = {},
        onBack: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSignedIn = onSignedIn
        self.onBack = onBack
    }

    var body: some View {
        MapBackgroundView()
            .overlay { scrim }
            .overlay { content }
            // The container makes the identifier discoverable and keeps
            // any child elements visible to VoiceOver and UI tests.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("authenticationScreen")
            .preferredColorScheme(.light)
            .alert(
                String(localized: "Couldn't sign in"),
                isPresented: isShowingError,
                presenting: viewModel.errorMessage
            ) { _ in
                Button(String(localized: "OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }

    /// Soft fades that keep the text and buttons readable over the map.
    /// They follow the content, also when large text makes it scroll.
    private var scrim: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            ZStack {
                fade(covering: headlineFrame.maxY - frame.minY, from: .top, in: frame.height)
                fade(covering: frame.maxY - buttonsFrame.minY, from: .bottom, in: frame.height)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nearly opaque over `length` points from `edge`, then fading out.
    private func fade(covering length: CGFloat, from edge: VerticalEdge, in height: CGFloat) -> some View {
        let covered = min(max(length, 0), height)
        let total = covered + 56
        return LinearGradient(
            stops: [
                .init(color: OnboardingPalette.land, location: 0),
                .init(color: OnboardingPalette.land.opacity(0.85), location: covered / total),
                .init(color: OnboardingPalette.land.opacity(0), location: 1)
            ],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: total)
        .frame(maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
    }

    /// Scrolls only when large text does not fit the screen.
    private var content: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    // In its own row, so that the title stays centered.
                    VStack(spacing: 8) {
                        backButton
                            .frame(maxWidth: .infinity, alignment: .leading)
                        headline
                    }
                    Spacer(minLength: 0)
                    buttons
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var backButton: some View {
        Button(action: onBack) {
            Image(systemName: "chevron.backward")
                .font(.headline)
                .foregroundStyle(Color(.brandDark))
                .frame(width: max(backButtonSize, 44), height: max(backButtonSize, 44))
                .background(Color.white, in: Circle())
                .overlay { Circle().strokeBorder(Color(.brandDark), lineWidth: 1) }
                .contentShape(Circle())
                .shadow(color: OnboardingPalette.ink.opacity(0.12), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isSigningIn)
        .accessibilityLabel(String(localized: "Back"))
        .accessibilityIdentifier("authenticationBackButton")
    }

    private var headline: some View {
        VStack(spacing: 12) {
            Text(viewModel.title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(viewModel.description)
                .font(.body)
            Text(viewModel.limitationsNote)
                .font(.subheadline)
                .accessibilityIdentifier("authenticationLimitationsNote")
        }
        .foregroundStyle(OnboardingPalette.ink)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headlineFrame = $0 }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            signInButton(
                .apple,
                title: String(localized: "Continue with Apple"),
                icon: Image(systemName: "apple.logo"),
                prominence: .primary
            )
            .accessibilityIdentifier("authenticationAppleButton")
            signInButton(
                .google,
                title: String(localized: "Continue with Google"),
                icon: Image(.googleLogo),
                prominence: .secondary
            )
            .accessibilityIdentifier("authenticationGoogleButton")
        }
        // Keeps the buttons from stretching across an iPad.
        .frame(maxWidth: 560)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { buttonsFrame = $0 }
    }

    private func signInButton(
        _ provider: AuthenticationProvider,
        title: String,
        icon: Image,
        prominence: OnboardingButtonStyle.Prominence
    ) -> some View {
        let isLoading = viewModel.signingInProvider == provider

        return Button {
            Task {
                if await viewModel.signIn(with: provider) {
                    onSignedIn()
                }
            }
        } label: {
            AuthenticationButtonLabel(
                title: title,
                icon: icon,
                isLoading: isLoading,
                spinnerColor: prominence == .primary ? .white : Color(.brandDark)
            )
        }
        .buttonStyle(OnboardingButtonStyle(prominence: prominence))
        // The loading button stays enabled, so that it does not dim.
        .disabled(viewModel.isSigningIn && !isLoading)
        .allowsHitTesting(!isLoading)
        .accessibilityValue(isLoading ? String(localized: "In progress") : "")
    }
}

#Preview {
    AuthenticationView()
}
