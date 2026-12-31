import SwiftUI
import XCTest
@testable import Pathfinder

/// The main screen around the map token. No test gives the screen a token with
/// `.mapbox` rendering, because that would create a real Mapbox map.
@MainActor
final class MainViewMapTokenTests: XCTestCase {

    @Observable
    final class Phase {
        var value: ScenePhase = .active
        /// The phase that the hosted hierarchy has seen.
        @ObservationIgnored var delivered: ScenePhase = .active
    }

    private struct Probe: View {
        @Environment(\.scenePhase) private var scenePhase
        let phase: Phase

        var body: some View {
            Color.clear.onChange(of: scenePhase) { _, value in phase.delivered = value }
        }
    }

    private struct Harness: View {
        let phase: Phase
        let content: MainView

        var body: some View {
            content
                .background(Probe(phase: phase))
                .environment(\.scenePhase, phase.value)
        }
    }

    private var hosted: HostedView?
    private var tokens: GatedMapboxTokens!
    private var locations: FakeLocationProvider!
    private var viewModel: MainViewModel!
    private let phase = Phase()

    override func setUp() async throws {
        tokens = GatedMapboxTokens()
        locations = FakeLocationProvider()
        viewModel = MainViewModel(locationProvider: locations, mapboxTokens: tokens)
    }

    override func tearDown() async throws {
        tokens.answer(.failure(MapboxTokenError.network))
        hosted?.tearDown()
        hosted = nil
    }

    private func host(_ rendering: MapRendering) throws -> HostedView {
        let view = Harness(phase: phase, content: MainView(viewModel: viewModel, mapRendering: rendering))
        let hosted = try HostedView(view)
        self.hosted = hosted
        return hosted
    }

    private func mapboxViews(_ hosted: HostedView) -> [String] {
        hosted.viewClassNames.filter { $0.contains("Mapbox") || $0.contains("MapView") }
    }

    private func assertEventually(
        _ hosted: HostedView,
        _ condition: () -> Bool,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await hosted.waitUntil(condition)
        XCTAssertTrue(met, message, file: file, line: line)
    }

    func testPlaceholder_requestsNoToken() async throws {
        let hosted = try host(.placeholder)
        await assertEventually(hosted) { self.locations.isObserved }
        await assertEventually(hosted) { !hosted.recognizedText().isEmpty }

        XCTAssertEqual(tokens.calls, 0)
        XCTAssertEqual(viewModel.mapToken.state, .idle)
    }

    func testPlaceholder_showsNoNoticeEvenAfterAFailure() async throws {
        let load = Task { await viewModel.mapToken.load() }
        let waiting = await eventually { self.tokens.pendingCount == 1 }
        XCTAssertTrue(waiting)
        tokens.answer(.failure(MapboxTokenError.network))
        await load.value

        let hosted = try host(.placeholder)
        await assertEventually(hosted) { self.locations.isObserved }
        await assertEventually(hosted) { !hosted.recognizedText().isEmpty }

        XCTAssertFalse(hosted.recognizedText().contains("Retry"), hosted.recognizedText())
        XCTAssertFalse(hosted.recognizedText().contains("internet"), hosted.recognizedText())
    }

    func testMapbox_withoutToken_loadsAndCreatesNoMapboxView() async throws {
        let hosted = try host(.mapbox)

        await assertEventually(hosted) { self.tokens.pendingCount == 1 }
        await assertEventually(hosted) { !hosted.recognizedText().isEmpty }

        XCTAssertEqual(viewModel.mapToken.state, .loading)
        XCTAssertEqual(mapboxViews(hosted), [])
        XCTAssertFalse(hosted.recognizedText().contains("Retry"), hosted.recognizedText())
    }

    func testMapbox_failure_showsTheNoticeAndStillNoMapboxView() async throws {
        for (error, phrase) in [(MapboxTokenError.network, "internet"), (.notConfigured, "available")] {
            tokens = GatedMapboxTokens()
            viewModel = MainViewModel(locationProvider: locations, mapboxTokens: tokens)
            let hosted = try host(.mapbox)
            await assertEventually(hosted) { self.tokens.pendingCount == 1 }

            tokens.answer(.failure(error))

            await assertEventually(hosted, {
                let text = hosted.recognizedText()
                return text.contains("Retry") && text.contains(phrase)
            }, hosted.recognizedText())
            XCTAssertEqual(mapboxViews(hosted), [])
            XCTAssertFalse(hosted.recognizedText().contains("Touch and hold"), "There is no map to touch")
            let attachment = XCTAttachment(image: hosted.screenshot())
            attachment.name = "Map token failure \(error)"
            attachment.lifetime = .keepAlways
            add(attachment)
            hosted.tearDown()
        }
    }

    func testMapbox_becomingActiveAgain_retriesAFailedLoad() async throws {
        let hosted = try host(.mapbox)
        await assertEventually(hosted) { self.tokens.pendingCount == 1 }
        tokens.answer(.failure(MapboxTokenError.network))
        await assertEventually(hosted) { self.viewModel.mapToken.state == .failed(.network) }

        phase.value = .background
        await assertEventually(hosted) { self.phase.delivered == .background }
        XCTAssertEqual(tokens.calls, 1)
        phase.value = .active

        await assertEventually(hosted) { self.tokens.calls == 2 }
        XCTAssertEqual(viewModel.mapToken.state, .loading)
    }

    func testNoticeMessages() {
        let network = MapTokenNoticeView.message(for: .network)
        let notConfigured = MapTokenNoticeView.message(for: .notConfigured)

        XCTAssertNotEqual(network, notConfigured)
        XCTAssertEqual(MapTokenNoticeView.message(for: .cancelled), notConfigured)
    }
}
