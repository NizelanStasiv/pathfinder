//
//  SubscriptionViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation
import Observation

@Observable
final class SubscriptionViewModel {
    private(set) var model: SubscriptionModel
    /// The alert to show, if any.
    private(set) var prompt: SubscriptionPrompt?
    /// `nil` while nothing is running.
    private(set) var workingAction: SubscriptionAction?
    /// How often this screen has ended a plan. Unlike `isSubscribed`, it does not
    /// change with the user or with an unknown plan.
    private(set) var endedSubscriptionCount = 0
    /// `nil` for a guest.
    private var userID: String?

    private let authenticationService: any AuthenticationServicing
    private let premiumStatus: PremiumStatus

    var title: String {
        model.title
    }

    var description: String {
        model.description
    }

    var priceText: String {
        String(localized: "\(model.price) per month")
    }

    var benefits: [SubscriptionModel.Benefit] {
        model.benefits
    }

    var isGuest: Bool {
        userID == nil
    }

    var isSubscribed: Bool {
        userID.map { premiumStatus.plan(for: $0) == .pro } ?? false
    }

    var isWorking: Bool {
        workingAction != nil
    }

    /// The action waiting for the user to confirm it.
    var confirmation: SubscriptionAction? {
        guard case .confirmation(let action) = prompt else { return nil }
        return action
    }

    var notice: SubscriptionNotice? {
        guard case .notice(let notice) = prompt else { return nil }
        return notice
    }

    init(
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        premiumStatus: PremiumStatus = PremiumStatus(),
        model: SubscriptionModel = .pro
    ) {
        self.authenticationService = authenticationService
        self.premiumStatus = premiumStatus
        self.model = model
        userID = authenticationService.currentUser?.id
    }

    func requestPurchase() {
        request(.purchase)
    }

    func requestRestore() {
        request(.restore)
    }

    /// Does nothing unless subscribed.
    func requestEndSubscription() {
        request(.endSubscription)
    }

    /// Runs the confirmed action. Does nothing for a guest, or while another
    /// action is running.
    ///
    /// The action is a parameter because closing the alert clears `prompt`,
    /// possibly before this runs.
    func confirm(_ action: SubscriptionAction) async {
        guard !isWorking else { return }
        prompt = nil
        userID = authenticationService.currentUser?.id
        guard let userID else { return }
        workingAction = action
        defer { workingAction = nil }

        do {
            switch action {
            case .purchase:
                // The screen itself shows the result.
                try await premiumStatus.activate(.pro, for: userID)
            case .restore:
                let plan = try await premiumStatus.refresh(for: userID)
                prompt = .notice(plan == nil ? .nothingToRestore : .restored)
            case .endSubscription:
                // The screen itself shows the result.
                try await premiumStatus.cancel(for: userID)
                if !isSubscribed {
                    endedSubscriptionCount += 1
                }
            }
        } catch {
            // The store logs it.
            prompt = .notice(.failed(action, Self.failure(for: error)))
        }
    }

    func dismissPrompt() {
        prompt = nil
    }

    private func request(_ action: SubscriptionAction) {
        guard !isWorking else { return }
        userID = authenticationService.currentUser?.id
        // A subscriber has nothing to buy.
        guard action != .purchase || !isSubscribed else { return }
        guard action != .endSubscription || isSubscribed else { return }
        prompt = .confirmation(action)
    }

    private static func failure(for error: any Error) -> SubscriptionNotice.Failure {
        if error as? PremiumError == .unrecognizedPlan {
            return .unrecognizedPlan
        }
        // The shared mapping also covers Firestore and timeout errors.
        return AuthenticationError(error) == .network ? .offline : .unknown
    }
}
