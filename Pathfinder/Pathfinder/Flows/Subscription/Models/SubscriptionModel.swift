//
//  SubscriptionModel.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// What the subscription screen offers. Nothing is charged: it is a test.
nonisolated struct SubscriptionModel: Equatable {
    /// Something a subscriber gets.
    struct Benefit: Equatable, Identifiable {
        let id: String
        let systemImage: String
        let title: String
        let detail: String
    }

    let title: String
    let description: String
    /// For one month, without the period.
    let price: String
    let benefits: [Benefit]

    static var pro: SubscriptionModel {
        SubscriptionModel(
            title: String(localized: "Pathfinder Pro"),
            description: String(localized: "This is only a test subscription. You will not be charged."),
            price: "$9.99",
            benefits: [
                Benefit(
                    id: "history",
                    systemImage: "clock.arrow.circlepath",
                    title: String(localized: "Longer path history"),
                    detail: String(localized: """
                        Saved paths in history go from \(PremiumStatus.freeHistoryLimit) \
                        to \(PremiumStatus.proHistoryLimit).
                        """)
                ),
                Benefit(
                    id: "transit",
                    systemImage: "tram.fill",
                    title: String(localized: "More cities with public transport"),
                    detail: String(localized: """
                        Free routes cover \(FreeTransitCity.kyiv.name) and \(FreeTransitCity.newYork.name). \
                        Pro adds other cities worldwide, such as Lviv, London and Tokyo, \
                        where public transport data is available.
                        """)
                )
            ]
        )
    }
}
