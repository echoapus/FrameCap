import XCTest
@testable import FrameCap

final class CaptureTimesTests: XCTestCase {
    func testFixedCountIncludesBothEnds() {
        XCTAssertEqual(CaptureTimes.times(.count(1), in: 0...10), [0])
        XCTAssertEqual(CaptureTimes.times(.count(3), in: 0...10), [0, 5, 10])
        XCTAssertEqual(CaptureTimes.times(.count(3), in: 2...4), [2, 3, 4])
        XCTAssertEqual(CaptureTimes.times(.count(50), in: 0...1).last, 1)
    }

    func testZeroLengthRangeGivesOneFrame() {
        XCTAssertEqual(CaptureTimes.times(.count(500), in: 5...5), [5])
        XCTAssertEqual(CaptureTimes.times(.interval(1), in: 5...5), [5])
    }

    func testIntervalKeepsLastFrameDespiteRounding() throws {
        let times = CaptureTimes.times(.interval(0.1), in: 0...0.3)
        XCTAssertEqual(times.count, 4)
        let last = try XCTUnwrap(times.last)
        XCTAssertEqual(last, 0.3, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(last, 0.3)
        XCTAssertEqual(CaptureTimes.count(.interval(0.1), in: 100...100.3), 4)
        XCTAssertEqual(CaptureTimes.count(.interval(1.0 / 30), in: 0...2.999), 90)
    }

    func testIntervalStopsBeforeEndWhenNotDivisible() {
        XCTAssertEqual(CaptureTimes.times(.interval(2), in: 1...6), [1, 3, 5])
        XCTAssertEqual(CaptureTimes.times(.interval(1000), in: 0...999.9995), [0])
    }

    func testInvalidSettingsGiveNothing() {
        let modes: [CaptureMode] = [
            .count(0), .count(-1), .interval(0), .interval(0.0005), .interval(.nan), .interval(.infinity),
        ]
        for mode in modes {
            XCTAssertEqual(CaptureTimes.count(mode, in: 0...10), 0, "\(mode)")
            XCTAssertEqual(CaptureTimes.times(mode, in: 0...10), [], "\(mode)")
        }
        XCTAssertEqual(CaptureTimes.count(.count(3), in: 0...Double.infinity), 0)
    }

    func testDistinctCountIsLimitedByFrames() {
        XCTAssertEqual(CaptureTimes.distinctCount(.count(500), in: 0...2.999, fps: 30), 90)
        XCTAssertEqual(CaptureTimes.distinctCount(.count(10), in: 0...2.999, fps: 30), 10)
        XCTAssertEqual(CaptureTimes.distinctCount(.count(500), in: 0...2.999, fps: nil), 500)
        XCTAssertEqual(CaptureTimes.distinctCount(.count(0), in: 0...2.999, fps: 30), 0)
    }

    func testNearbyCoversEveryFrameWithinHalfSecond() {
        func offsets(_ seconds: Double, _ fps: Double, _ video: ClosedRange<Double>) -> [Int] {
            CaptureTimes.times(.interval(1 / fps), in: CaptureTimes.nearby(seconds, fps: fps, in: video))
                .map { Int((($0 - seconds) * fps).rounded(.down)) }
        }
        XCTAssertEqual(offsets(5, 30, 0...10), Array(-15...15))
        XCTAssertEqual(offsets(5, 240, 0...10), Array(-120...120))
        XCTAssertEqual(offsets(0, 30, 0...10), Array(0...15))
        XCTAssertEqual(offsets(0.1, 30, 0...10), Array(-3...15))
        XCTAssertEqual(offsets(299.0 / 30, 30, 0...9.999), Array(-15...0))
        XCTAssertEqual(offsets(0, 30, 0...0), [0])
    }

    func testFrameRateRestoresExactNTSCRates() throws {
        for (nominal, exact) in [(Float(24_000) / 1001, 24_000.0 / 1001), (Float(30_000) / 1001, 30_000.0 / 1001),
                                 (Float(60_000) / 1001, 60_000.0 / 1001), (30, 30), (29.5, 29.5)] {
            XCTAssertEqual(try XCTUnwrap(VideoImportService.frameRate(nominal)), exact, accuracy: 1e-12)
        }
        XCTAssertNil(VideoImportService.frameRate(0))
        XCTAssertNil(VideoImportService.frameRate(.nan))
    }

    func testLimitIs500() {
        XCTAssertEqual(CaptureTimes.times(.count(500), in: 0...10).count, 500)
        XCTAssertEqual(CaptureTimes.times(.interval(0.1), in: 0...49.9).count, 500)

        let overLimit: [(CaptureMode, ClosedRange<Double>)] = [
            (.count(501), 0...10), (.count(501), 5...5), (.interval(0.1), 0...50), (.interval(0.1), 0...1e18),
        ]
        for (mode, range) in overLimit {
            XCTAssertEqual(CaptureTimes.count(mode, in: range), 501, "\(mode) \(range)")
            XCTAssertEqual(CaptureTimes.times(mode, in: range), [], "\(mode) \(range)")
        }
    }
}
