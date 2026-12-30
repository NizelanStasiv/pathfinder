//
//  OnboardingView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct OnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: OnboardingViewModel
    @State private var mapFrame: CGRect = .zero
    @State private var headlineFrame: CGRect = .zero
    @State private var buttonsFrame: CGRect = .zero
    @State private var isContentVisible = false

    private let onLogin: () -> Void
    private let onContinueAsGuest: () -> Void

    init(
        viewModel: OnboardingViewModel = OnboardingViewModel(),
        onLogin: @escaping () -> Void,
        onContinueAsGuest: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onLogin = onLogin
        self.onContinueAsGuest = onContinueAsGuest
    }

    var body: some View {
        // Only the map sizes the screen. Everything that depends on measured
        // frames is an overlay, so it cannot move the frames it is built from.
        MapBackgroundView()
            .overlay { route }
            .overlay {
                scrim
                    .opacity(isContentVisible ? 1 : 0)
                    .animation(.easeIn(duration: 0.4), value: isContentVisible)
            }
            .overlay {
                content
                    .opacity(isContentVisible ? 1 : 0)
                    .animation(.easeIn(duration: 0.4), value: isContentVisible)
            }
        // The container makes the identifier discoverable and keeps
        // any child elements visible to VoiceOver and UI tests.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboardingScreen")
        .preferredColorScheme(.light)
        .onAppear {
            isContentVisible = true
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: viewModel.pause()
            case .active: viewModel.resume()
            default: break
            }
        }
        .onChange(of: viewport, initial: true) { _, viewport in
            if let viewport {
                viewModel.updateViewport(viewport)
            }
        }
        // Cancelled by SwiftUI when the screen disappears.
        .task(id: JourneyClock(
            legID: viewModel.currentLeg?.id,
            legStartDate: viewModel.currentLeg?.startDate,
            isRunning: isJourneyRunning
        )) {
            await waitForArrival()
        }
    }

    private struct JourneyClock: Equatable {
        let legID: Int?
        /// Changes when a resume shifts the leg.
        let legStartDate: Date?
        let isRunning: Bool
    }

    private var isJourneyRunning: Bool {
        !reduceMotion && viewModel.pauseDate == nil
    }

    private func waitForArrival() async {
        guard isJourneyRunning, let leg = viewModel.currentLeg else { return }
        let remaining = leg.totalDuration - Date.now.timeIntervalSince(leg.startDate)
        do {
            try await Task.sleep(for: .seconds(max(remaining, 0)))
        } catch {
            return
        }
        guard !Task.isCancelled, viewModel.currentLeg?.id == leg.id else { return }
        viewModel.advance()
    }

    /// `nil` until the whole layout has been measured.
    private var viewport: JourneyViewport? {
        JourneyViewport.measured(
            mapSize: mapFrame.size,
            headlineFrame: headlineFrame.offsetBy(dx: -mapFrame.minX, dy: -mapFrame.minY),
            buttonsFrame: buttonsFrame.offsetBy(dx: -mapFrame.minX, dy: -mapFrame.minY)
        )
    }

    private var route: some View {
        GeometryReader { proxy in
            RouteLayerView(
                currentLeg: viewModel.currentLeg,
                previousLeg: viewModel.previousLeg,
                transform: MapViewportTransform(mapSize: viewModel.map.size, viewSize: proxy.size),
                isAnimated: !reduceMotion,
                pauseDate: viewModel.pauseDate
            )
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mapFrame = $0 }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Soft fades that keep the headline and buttons readable over the map.
    /// Their heights are capped so that the middle of the map always shows.
    private var scrim: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [OnboardingPalette.land, OnboardingPalette.land.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: min(max(headlineFrame.maxY + 40, 0), proxy.size.height * 0.35))
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [OnboardingPalette.land.opacity(0), OnboardingPalette.land],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: min(max(mapFrame.maxY - buttonsFrame.minY + 40, 0), proxy.size.height * 0.45))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Scrolls only when large text does not fit the screen.
    private var content: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    headline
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

    private var headline: some View {
        Text(viewModel.title)
            .font(.largeTitle.bold())
            .foregroundStyle(OnboardingPalette.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headlineFrame = $0 }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button(String(localized: "Log in or sign up"), action: onLogin)
                .buttonStyle(OnboardingButtonStyle(prominence: .primary))
                .accessibilityIdentifier("onboardingLoginButton")
            Button(String(localized: "Continue as guest"), action: onContinueAsGuest)
                .buttonStyle(OnboardingButtonStyle(prominence: .secondary))
                .accessibilityIdentifier("onboardingGuestButton")
        }
        // Keeps the buttons from stretching across an iPad.
        .frame(maxWidth: 560)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { buttonsFrame = $0 }
    }
}

#Preview {
    OnboardingView(onLogin: {}, onContinueAsGuest: {})
}
