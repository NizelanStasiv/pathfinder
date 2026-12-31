//
//  SubscriptionPrompt.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// What the user asks the subscription screen to do.
nonisolated enum SubscriptionAction: Equatable {
    case purchase
    case restore
    /// Cancels the subscription. Not to be confused with dismissing an alert.
    case endSubscription
}

/// The result of an action that has to be told to the user.
nonisolated enum SubscriptionNotice: Equatable {
    enum Failure: Equatable {
        case offline
        /// The stored plan is one that this version of the app does not know.
        case unrecognizedPlan
        case unknown
    }

    case restored
    case nothingToRestore
    case failed(SubscriptionAction, Failure)

    var title: String {
        switch self {
        case .restored:
            String(localized: "Purchase restored")
        case .nothingToRestore:
            String(localized: "No subscription found")
        case .failed(.purchase, _):
            String(localized: "Couldn't complete purchase")
        case .failed(.restore, _):
            String(localized: "Couldn't restore purchase")
        case .failed(.endSubscription, _):
            String(localized: "Couldn't cancel subscription")
        }
    }

    var message: String {
        switch self {
        case .restored:
            String(localized: "Pathfinder Pro is active on your account.")
        case .nothingToRestore:
            String(localized: "There is no Pathfinder Pro subscription on this account.")
        case .failed(_, .offline):
            String(localized: "Check your internet connection and try again.")
        case .failed(_, .unrecognizedPlan):
            String(localized: "Your account has a plan that this version doesn't support. Update the app and try again.")
        case .failed(_, .unknown):
            String(localized: "Something went wrong. Please try again.")
        }
    }
}

/// The one alert of the subscription screen.
nonisolated enum SubscriptionPrompt: Equatable {
    /// Warns that nothing is real before the action runs.
    case confirmation(SubscriptionAction)
    case notice(SubscriptionNotice)
}
