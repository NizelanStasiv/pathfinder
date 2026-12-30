import XCTest
@testable import Pathfinder

@MainActor
final class OfflineDownloadTests: XCTestCase {

    private var stream: AsyncThrowingStream<Double, any Error>!
    private var download: OfflineDownload!
    private let failures = CallCounter()

    override func setUp() async throws {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Double.self, throwing: (any Error).self)
        self.stream = stream
        let failures = failures
        download = OfflineDownload(regionID: "r", continuation: continuation) { failures.increment() }
    }

    /// Call only after the download finished, or it waits forever.
    private func drain() async -> (values: [Double], error: OfflineMapError?) {
        var values: [Double] = []
        do {
            for try await value in stream { values.append(value) }
            return (values, nil)
        } catch {
            return (values, error as? OfflineMapError)
        }
    }

    private func load(_ counter: CallCounter) -> OfflineLoad {
        OfflineLoad { counter.increment() }
    }

    private func finish() {
        download.complete(.stylePack, error: nil)
        download.complete(.region, error: nil)
    }

    private func assertMonotonic(_ values: [Double], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(values.allSatisfy { $0.isFinite && (0...1).contains($0) }, "\(values)", file: file, line: line)
        XCTAssertEqual(values, values.sorted(), file: file, line: line)
    }

    func testProgress_withZeroRequired_yieldsNothingUntilDone() async {
        download.update(.stylePack, completed: 0, required: 0)
        download.update(.region, completed: 5, required: 0)
        finish()

        let result = await drain()

        XCTAssertEqual(result.values, [1])
        XCTAssertNil(result.error)
    }

    func testProgress_withGrowingRequired_neverGoesBack() async {
        download.update(.region, completed: 5, required: 10)
        download.update(.region, completed: 6, required: 100)
        download.update(.region, completed: 90, required: 100)
        download.update(.stylePack, completed: 1, required: 1)
        download.update(.stylePack, completed: 1, required: 50)
        finish()

        let values = await drain().values

        assertMonotonic(values)
        XCTAssertEqual(values.count, 4, "\(values)")
        XCTAssertEqual(values.first ?? 0, 0.45, accuracy: 1e-9)
        XCTAssertEqual(values.last, 1)
    }

    func testProgress_bothCountsFull_staysBelowOneUntilBothComplete() async {
        download.update(.stylePack, completed: 20, required: 10)
        download.update(.region, completed: 20, required: 10)
        download.complete(.region, error: nil)
        XCTAssertFalse(download.isFinished)
        download.complete(.region, error: nil)
        XCTAssertFalse(download.isFinished, "The same part twice is not both parts")
        download.complete(.stylePack, error: nil)
        XCTAssertTrue(download.isFinished)

        let values = await drain().values

        assertMonotonic(values)
        XCTAssertEqual(values.filter { $0 == 1 }.count, 1)
        XCTAssertEqual(values.dropLast().max() ?? 0, 0.99, accuracy: 1e-9)
    }

    func testFailureOfEitherPart_cancelsBothLoadsAndFailsOnce() async {
        let style = CallCounter()
        let region = CallCounter()
        download.attach(load(style))
        download.attach(load(region))

        download.complete(.stylePack, error: .storage)
        download.complete(.region, error: .cancelled)
        download.fail(.network)
        download.update(.region, completed: 1, required: 1)
        download.complete(.region, error: nil)

        let result = await drain()
        XCTAssertEqual(result.error, .storage)
        XCTAssertEqual(result.values, [])
        XCTAssertEqual(style.count, 1)
        XCTAssertEqual(region.count, 1)
        XCTAssertEqual(failures.count, 1)
    }

    func testAttach_afterFailure_cancelsAtOnce() {
        download.fail(.network)
        let late = CallCounter()

        download.attach(load(late))

        XCTAssertEqual(late.count, 1)
    }

    func testAfterSuccess_nothingCancelsOrFails() async {
        let early = CallCounter()
        download.attach(load(early))
        finish()
        let late = CallCounter()
        download.attach(load(late))
        download.fail(.cancelled)

        let result = await drain()

        XCTAssertNil(result.error)
        XCTAssertEqual(early.count, 0)
        XCTAssertEqual(late.count, 0)
        XCTAssertEqual(failures.count, 0)
    }

    func testConcurrentCallbacks_keepProgressMonotonic() async {
        let download: OfflineDownload = download
        await Task.detached {
            DispatchQueue.concurrentPerform(iterations: 500) { index in
                download.update(index % 2 == 0 ? .region : .stylePack, completed: UInt64(index), required: 500)
            }
        }.value
        finish()

        let values = await drain().values

        assertMonotonic(values)
        XCTAssertEqual(values.last, 1)
    }

    func testCancel_endsStreamWithoutErrorAndCleansUpOnce() async {
        let style = CallCounter()
        let region = CallCounter()
        download.attach(load(style))
        download.attach(load(region))
        download.update(.region, completed: 1, required: 2)

        download.cancel()
        download.cancel()
        download.fail(.network)
        download.complete(.stylePack, error: .storage)
        finish()
        let late = CallCounter()
        download.attach(load(late))

        let result = await drain()
        XCTAssertNil(result.error)
        XCTAssertFalse(result.values.contains(1), "\(result.values)")
        XCTAssertTrue(download.isFinished)
        XCTAssertEqual([style.count, region.count, late.count], [1, 1, 1])
        XCTAssertEqual(failures.count, 1)
    }
}
