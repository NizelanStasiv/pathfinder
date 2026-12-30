import Observation
import XCTest
@testable import Pathfinder

@MainActor
final class AppViewModelTests: XCTestCase {

    func testInit_withoutArgument_startsOnOnboarding() {
        XCTAssertEqual(AppViewModel().currentFlow, .onboarding)
    }

    func testInit_withInitialFlow_usesInjectedFlow() {
        for flow in AppFlow.allCases {
            XCTAssertEqual(AppViewModel(initialFlow: flow).currentFlow, flow)
        }
    }

    func testAppFlow_containsExactlyThreeFlows() {
        XCTAssertEqual(AppFlow.allCases, [.onboarding, .authentication, .mainTabBar])
    }

    func testShow_transitionsBetweenEveryPairOfFlows() {
        for source in AppFlow.allCases {
            for destination in AppFlow.allCases where destination != source {
                let viewModel = AppViewModel(initialFlow: source)

                viewModel.show(destination)

                XCTAssertEqual(viewModel.currentFlow, destination, "\(source) -> \(destination)")
            }
        }
    }

    func testShow_currentFlowAgain_keepsFlow() {
        for flow in AppFlow.allCases {
            let viewModel = AppViewModel(initialFlow: flow)

            viewModel.show(flow)

            XCTAssertEqual(viewModel.currentFlow, flow)
        }
    }

    func testShow_newFlow_notifiesObservers() {
        let viewModel = AppViewModel()
        let changed = expectation(description: "currentFlow observation fired")
        withObservationTracking {
            _ = viewModel.currentFlow
        } onChange: {
            changed.fulfill()
        }

        viewModel.show(.authentication)

        wait(for: [changed], timeout: 1)
        XCTAssertEqual(viewModel.currentFlow, .authentication)
    }
}

// MARK: - Back from authentication

@MainActor
final class AppViewModelBackNavigationTests: XCTestCase {

    private func assert(
        _ viewModel: AppViewModel,
        shows flow: AppFlow,
        tab: MainTab = .main,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(viewModel.currentFlow, flow, file: file, line: line)
        XCTAssertEqual(viewModel.initialTab, tab, file: file, line: line)
    }

    func testInit_startsOnMainTab() {
        for flow in AppFlow.allCases {
            XCTAssertEqual(AppViewModel(initialFlow: flow).initialTab, .main)
        }
    }

    func testBack_afterOpeningFromOnboarding_returnsToOnboarding() {
        let viewModel = AppViewModel()

        viewModel.openAuthentication()
        assert(viewModel, shows: .authentication)
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .onboarding)
    }

    func testBack_afterOpeningFromTabBar_returnsToAccountTab() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)

        viewModel.openAuthentication()
        assert(viewModel, shows: .authentication)
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .mainTabBar, tab: .account)
    }

    func testBack_repeatedFromAccountTab_keepsReturningThere() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)

        for _ in 0..<3 {
            viewModel.openAuthentication()
            viewModel.leaveAuthentication()

            assert(viewModel, shows: .mainTabBar, tab: .account)
        }
    }

    func testDoubleOpen_keepsTheOriginalOrigin() {
        for (origin, tab) in [(AppFlow.mainTabBar, MainTab.account), (.onboarding, .main)] {
            let viewModel = AppViewModel(initialFlow: origin)

            viewModel.openAuthentication()
            viewModel.openAuthentication()
            assert(viewModel, shows: .authentication)
            viewModel.leaveAuthentication()

            assert(viewModel, shows: origin, tab: tab)
        }
    }

    func testDoubleLeave_staysOnAccountTab() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        viewModel.openAuthentication()

        viewModel.leaveAuthentication()
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .mainTabBar, tab: .account)
    }

    func testLeave_outsideAuthentication_isIgnored() {
        for flow in [AppFlow.onboarding, .mainTabBar] {
            let viewModel = AppViewModel(initialFlow: flow)

            viewModel.leaveAuthentication()

            assert(viewModel, shows: flow)
        }
    }

    /// A late Back tap must not undo a completed sign-in.
    func testLeave_afterSignIn_keepsMainTab() {
        let viewModel = AppViewModel()
        viewModel.openAuthentication()
        viewModel.show(.mainTabBar)

        viewModel.leaveAuthentication()

        assert(viewModel, shows: .mainTabBar)
    }

    func testSignIn_afterBackFromAccount_startsOnMain() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        viewModel.openAuthentication()
        viewModel.leaveAuthentication()
        viewModel.openAuthentication()

        viewModel.show(.mainTabBar)

        assert(viewModel, shows: .mainTabBar)
    }

    func testSignOutThenGuest_afterBackFromAccount_startsOnMain() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        viewModel.openAuthentication()
        viewModel.leaveAuthentication()

        viewModel.show(.onboarding)
        viewModel.show(.mainTabBar)

        assert(viewModel, shows: .mainTabBar)
    }

    func testOrigin_doesNotLeakIntoALaterVisitFromOnboarding() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        viewModel.openAuthentication()
        // Leaves without Back, as a completed sign-in does.
        viewModel.show(.mainTabBar)
        viewModel.show(.onboarding)

        viewModel.openAuthentication()
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .onboarding)
    }

    func testShow_authenticationDirectly_returnsToOnboarding() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)

        viewModel.show(.authentication)
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .onboarding)
    }

    func testBack_returnsToTheTabThatAskedForSignIn() {
        for tab in MainTab.allCases {
            let viewModel = AppViewModel(initialFlow: .mainTabBar)

            viewModel.openAuthentication(from: tab)
            assert(viewModel, shows: .authentication)
            viewModel.leaveAuthentication()

            assert(viewModel, shows: .mainTabBar, tab: tab)
        }
    }

    func testOpenFromATab_onOnboarding_ignoresTheTab() {
        let viewModel = AppViewModel()

        viewModel.openAuthentication(from: .settings)
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .onboarding)
    }

    func testDoubleOpen_keepsTheFirstTab() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)

        viewModel.openAuthentication(from: .main)
        viewModel.openAuthentication(from: .account)
        viewModel.leaveAuthentication()

        assert(viewModel, shows: .mainTabBar, tab: .main)
    }

    func testTab_doesNotCarryOverToALaterVisit() {
        for leavesWithBack in [true, false] {
            let viewModel = AppViewModel(initialFlow: .mainTabBar)
            viewModel.openAuthentication(from: .main)
            if leavesWithBack {
                viewModel.leaveAuthentication()
            } else {
                // A completed sign-in.
                viewModel.show(.mainTabBar)
            }

            viewModel.openAuthentication()
            viewModel.leaveAuthentication()

            assert(viewModel, shows: .mainTabBar, tab: .account)
        }
    }

    func testOpenAndLeaveAuthentication_notifyObservers() {
        let viewModel = AppViewModel(initialFlow: .mainTabBar)
        // Closures, because `openAuthentication` is overloaded.
        let actions: [() -> Void] = [
            { viewModel.openAuthentication() },
            { viewModel.leaveAuthentication() }
        ]
        for action in actions {
            let changed = expectation(description: "currentFlow observation fired")
            withObservationTracking {
                _ = viewModel.currentFlow
            } onChange: {
                changed.fulfill()
            }

            action()

            wait(for: [changed], timeout: 1)
        }
        assert(viewModel, shows: .mainTabBar, tab: .account)
    }
}

@MainActor
final class AppViewModelAuthenticationTests: XCTestCase {

    func testInit_signedInUser_startsOnMainTabBar() {
        let service = FakeAuthenticationService(currentUser: .stub())

        XCTAssertEqual(AppViewModel(authenticationService: service).currentFlow, .mainTabBar)
    }

    func testInit_signedOut_startsOnOnboarding() {
        let service = FakeAuthenticationService()

        XCTAssertEqual(AppViewModel(authenticationService: service).currentFlow, .onboarding)
    }
}
