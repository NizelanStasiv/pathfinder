import SwiftUI
import XCTest
@testable import Pathfinder

/// Hosted checks of the subscription screen. The screenshots are attached to the
/// report for visual review.
@MainActor
final class SubscriptionViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    private let user = AuthenticatedUser.stub()

    func testScreen_showsTheOffer() async throws {
        for scheme in [ColorScheme.light, .dark] {
            let hosted = try host(makeViewModel(), scheme: scheme)

            await assertShows(
                ["Pathfinder Pro", "will not be charged", "from 10 to 100", "public transport"],
                in: hosted
            )
            attach(hosted, "subscription-\(scheme)")
            hosted.scrollToBottom()
            await assertShows(["$9.99 per month", "Subscribe", "Restore purchase", "Privacy", "Terms"], in: hosted)
            hosted.tearDown()
        }
    }

    func testScreen_atLargestText_reachesTheLegalLinksByScrolling() async throws {
        let hosted = try host(makeViewModel(), size: .accessibility5)
        await assertShows(["Pathfinder"], in: hosted)

        XCTAssertTrue(hosted.scrollToBottom())

        await assertShows(["Terms"], in: hosted)
        attach(hosted, "subscription-xxxl-bottom")
    }

    func testSubscriber_seesTheActiveStateInsteadOfTheSubscribeButton() async throws {
        let premium = PremiumStatus(store: FakePremiumStore())
        try await premium.activate(.pro, for: user.id)
        let hosted = try host(makeViewModel(premium: premium))
        await assertShows(["Pathfinder Pro"], in: hosted)

        hosted.scrollToBottom()

        await assertShows(["is active", "Cancel subscription"], in: hosted)
        XCTAssertFalse(text(of: hosted).contains("Subscribe"), hosted.recognizedText())
        XCTAssertFalse(text(of: hosted).contains("Restore purchase"), hosted.recognizedText())
        attach(hosted, "subscription-active")
    }

    func testButtons_swapWhenTheSubscriptionStartsAndEnds() async throws {
        let premium = PremiumStatus(store: FakePremiumStore())
        let hosted = try host(makeViewModel(premium: premium))
        await assertShows(["Pathfinder Pro"], in: hosted)
        hosted.scrollToBottom()
        await assertShows(["Subscribe", "Restore purchase"], in: hosted)
        XCTAssertFalse(text(of: hosted).contains("Cancel subscription"), hosted.recognizedText())

        try await premium.activate(.pro, for: user.id)

        await assertShows(["is active", "Cancel subscription"], in: hosted)
        XCTAssertFalse(text(of: hosted).contains("Restore purchase"), hosted.recognizedText())

        try await premium.cancel(for: user.id)

        await assertShows(["Subscribe", "Restore purchase"], in: hosted)
        XCTAssertFalse(text(of: hosted).contains("Cancel subscription"), hosted.recognizedText())
        XCTAssertFalse(text(of: hosted).contains("is active"), hosted.recognizedText())
    }

    func testCancelConfirmation_saysWhatIsLost() async throws {
        let premium = PremiumStatus(store: FakePremiumStore())
        try await premium.activate(.pro, for: user.id)
        let viewModel = makeViewModel(premium: premium)
        let hosted = try host(viewModel)
        await assertShows(["Pathfinder Pro"], in: hosted)

        viewModel.requestEndSubscription()

        await assertShows(
            ["Cancel subscription?", "nothing to refund", "newest 10 paths", "stay saved but hidden", "Keep Pro"],
            in: hosted
        )
        attach(hosted, "subscription-cancel-confirmation")
    }

    func testPurchaseConfirmation_saysThatNothingIsCharged() async throws {
        for action in [SubscriptionAction.purchase, .restore] {
            let viewModel = makeViewModel()
            let hosted = try host(viewModel)
            await assertShows(["Pathfinder Pro"], in: hosted)

            switch action {
            case .purchase: viewModel.requestPurchase()
            case .restore: viewModel.requestRestore()
            case .endSubscription: XCTFail("Has its own test")
            }

            await assertShows(["not a real purchase", "No money will be charged, now or monthly", "Continue", "Cancel"], in: hosted)
            attach(hosted, "subscription-confirmation-\(action)")
            hosted.tearDown()
        }
    }

    func testGuestConfirmation_offersSignInInsteadOfContinue() async throws {
        let viewModel = makeViewModel(service: FakeAuthenticationService())
        let hosted = try host(viewModel)
        await assertShows(["Pathfinder Pro"], in: hosted)

        viewModel.requestPurchase()

        await assertShows(["not a real purchase", "now or monthly", "Sign in to continue", "Log in or sign up"], in: hosted)
        // The message ends with "to continue", which is not the button.
        let rest = text(of: hosted).replacingOccurrences(of: "to continue", with: "", options: .caseInsensitive)
        XCTAssertFalse(rest.contains("Continue"), hosted.recognizedText())
        attach(hosted, "subscription-guest-confirmation")
    }

    func testNotice_isShownAsAnAlert() async throws {
        let viewModel = makeViewModel()
        let hosted = try host(viewModel)
        await assertShows(["Pathfinder Pro"], in: hosted)

        await viewModel.confirm(.restore)

        await assertShows(["No subscription found"], in: hosted)
        attach(hosted, "subscription-nothing-to-restore")
    }

    private func makeViewModel(
        service: FakeAuthenticationService? = nil,
        premium: PremiumStatus? = nil
    ) -> SubscriptionViewModel {
        SubscriptionViewModel(
            authenticationService: service ?? FakeAuthenticationService(currentUser: user),
            premiumStatus: premium ?? PremiumStatus(store: FakePremiumStore())
        )
    }

    private func host(
        _ viewModel: SubscriptionViewModel,
        scheme: ColorScheme = .light,
        size: DynamicTypeSize = .large
    ) throws -> HostedView {
        let view = SubscriptionView(viewModel: viewModel)
            .preferredColorScheme(scheme)
            .dynamicTypeSize(size)
        let hosted = try HostedView(view)
        self.hosted = hosted
        return hosted
    }

    /// Lines are joined, because a sentence may wrap.
    private func text(of hosted: HostedView) -> String {
        hosted.recognizedText().replacingOccurrences(of: "\n", with: " ")
    }

    private func assertShows(
        _ parts: [String],
        in hosted: HostedView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let shown = await hosted.waitUntil {
            let text = self.text(of: hosted)
            return parts.allSatisfy(text.contains)
        }
        XCTAssertTrue(shown, hosted.recognizedText(), file: file, line: line)
    }

    private func attach(_ hosted: HostedView, _ name: String) {
        let attachment = XCTAttachment(image: hosted.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
