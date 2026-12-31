//
//  AccountViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Observation

@Observable
final class AccountViewModel {
    /// A failed sign-out or deletion, ready to be shown.
    struct Failure: Equatable {
        let title: String
        let message: String
    }

    /// What the saved history of the current user takes up.
    enum HistoryUsage: Equatable {
        /// Not read yet, or there is no user.
        case unknown
        case loaded(RouteHistoryUsage)
        case unavailable
    }

    private(set) var model: AccountModel
    /// `nil` for a guest.
    private(set) var user: AuthenticatedUser?
    private(set) var isDeletingAccount = false
    private(set) var failure: Failure?
    private(set) var isSavingHistory = false
    private(set) var isDeletingHistory = false
    private(set) var historyUsage = HistoryUsage.unknown

    private let authenticationService: any AuthenticationServicing
    private let routeHistoryStore: any RouteHistoryStoring
    private let premiumStatus: PremiumStatus
    /// Identifies the newest usage load, so older results are dropped.
    @ObservationIgnored private var usageRequest = 0

    var title: String {
        model.title
    }

    var displayName: String {
        trimmed(user?.displayName) ?? String(localized: "Signed in")
    }

    var email: String? {
        trimmed(user?.email)
    }

    /// `nil` when there is no name to take them from.
    var initials: String? {
        let letters = (trimmed(user?.displayName) ?? "")
            .split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
        return letters.isEmpty ? nil : String(letters).uppercased()
    }

    var isSubscribed: Bool {
        user.map { premiumStatus.plan(for: $0.id) == .pro } ?? false
    }

    var historyUsageText: String {
        switch historyUsage {
        case .unknown:
            "\u{2014}"
        case .unavailable:
            String(localized: "Unavailable")
        case .loaded(let usage):
            Self.text(for: usage)
        }
    }

    /// The number of saved paths, zero while it is not known.
    var savedPathCount: Int {
        guard case .loaded(let usage) = historyUsage else { return 0 }
        return usage.count
    }

    /// Also offered when the usage could not be read, as there may be paths.
    var canDeleteHistory: Bool {
        user != nil && (savedPathCount > 0 || historyUsage == .unavailable)
            && !isDeletingHistory && !isDeletingAccount
    }

    var historyDeletionMessage: String {
        guard case .loaded = historyUsage else {
            return String(localized: "All saved paths will be deleted from your account. This cannot be undone.")
        }
        return savedPathCount == 1
            ? String(localized: "1 saved path will be deleted from your account. This cannot be undone.")
            : String(localized: "\(savedPathCount) saved paths will be deleted from your account. This cannot be undone.")
    }

    init(
        authenticationService: any AuthenticationServicing = InertAuthenticationService(),
        model: AccountModel = AccountModel(title: String(localized: "Account")),
        routeHistoryStore: any RouteHistoryStoring = InertRouteHistoryStore(),
        premiumStatus: PremiumStatus = PremiumStatus()
    ) {
        self.authenticationService = authenticationService
        self.model = model
        self.routeHistoryStore = routeHistoryStore
        self.premiumStatus = premiumStatus
        user = authenticationService.currentUser
        isSavingHistory = user.map { routeHistoryStore.isSavingEnabled(for: $0.id) } ?? false
    }

    func makeSubscriptionViewModel() -> SubscriptionViewModel {
        SubscriptionViewModel(authenticationService: authenticationService, premiumStatus: premiumStatus)
    }

    /// The service is not observable, so the screen asks again when it appears.
    func refresh() {
        let previousID = user?.id
        user = authenticationService.currentUser
        // The numbers of one user must never show for another.
        if user?.id != previousID {
            historyUsage = .unknown
        }
        isSavingHistory = user.map { routeHistoryStore.isSavingEnabled(for: $0.id) } ?? false
    }

    func loadHistoryUsage() async {
        usageRequest += 1
        let request = usageRequest
        guard let userID = user?.id else { return }

        let result: HistoryUsage
        do {
            result = .loaded(try await routeHistoryStore.usage(for: userID))
        } catch {
            // The store logs it.
            result = .unavailable
        }
        guard request == usageRequest, user?.id == userID else { return }
        historyUsage = result
    }

    func setSavingHistory(_ isEnabled: Bool) {
        guard !isDeletingAccount, let userID = user?.id else { return }
        routeHistoryStore.setSavingEnabled(isEnabled, for: userID)
        isSavingHistory = isEnabled
    }

    /// Removes every saved path, then reads the usage again. Returns `true` on success.
    @discardableResult
    func deleteHistory() async -> Bool {
        guard !isDeletingHistory, !isDeletingAccount, let userID = user?.id else { return false }
        isDeletingHistory = true
        failure = nil
        defer { isDeletingHistory = false }

        var isDeleted = false
        do {
            try await routeHistoryStore.deleteAll(for: userID)
            isDeleted = true
        } catch {
            let message = (error as? RouteHistoryError) == .offline
                ? String(localized: "Check your internet connection and try again. Some paths may still be removed once the connection is back.")
                : String(localized: "Something went wrong. Please try again.")
            failure = Failure(title: String(localized: "Couldn't delete saved paths"), message: message)
        }
        // Also after a failure, which may have removed some of them.
        await loadHistoryUsage()
        return isDeleted
    }

    /// Returns `true` when the user signed out.
    @discardableResult
    func signOut() -> Bool {
        guard !isDeletingAccount, !isDeletingHistory else { return false }
        failure = nil

        do {
            try authenticationService.signOut()
            refresh()
            return true
        } catch {
            refresh()
            show(error, title: String(localized: "Couldn't sign out"))
            return false
        }
    }

    /// Returns `true` when the account was deleted. A call made while a
    /// deletion is running does nothing.
    @discardableResult
    func deleteAccount() async -> Bool {
        guard !isDeletingAccount, !isDeletingHistory else { return false }
        isDeletingAccount = true
        failure = nil
        defer { isDeletingAccount = false }

        // Read before the deletion, which leaves no current user.
        let userID = authenticationService.currentUser?.id
        do {
            try await authenticationService.deleteAccount()
            if let userID {
                // The paths went with the account; only the local choice is left.
                routeHistoryStore.clearPreference(for: userID)
                premiumStatus.forget(userID: userID)
            }
            refresh()
            return true
        } catch {
            refresh()
            show(error, title: String(localized: "Couldn't delete account"))
            return false
        }
    }

    func dismissError() {
        failure = nil
    }

    private func show(_ error: any Error, title: String) {
        failure = AuthenticationError(error).message.map { Failure(title: title, message: $0) }
    }

    private static func text(for usage: RouteHistoryUsage) -> String {
        let count = usage.count == 1
            ? String(localized: "1 path")
            : String(localized: "\(usage.count) paths")
        return "\(count) \u{00B7} \(sizeText(usage.sizeInBytes))"
    }

    private static func sizeText(_ bytes: Int64) -> String {
        // `ByteCountFormatStyle` gives anything below a kilobyte in bytes.
        guard bytes >= 1_000 else {
            // Rounded up to a tenth, so that stored data never reads as zero.
            let kilobytes = (Double(max(bytes, 0)) / 100).rounded(.up) / 10
            return Measurement(value: kilobytes, unit: UnitInformationStorage.kilobytes).formatted(
                .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number)
            )
        }
        return bytes.formatted(
            ByteCountFormatStyle(style: .file, allowedUnits: [.kb, .mb, .gb], spellsOutZero: false)
        )
    }

    private func trimmed(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }
}
