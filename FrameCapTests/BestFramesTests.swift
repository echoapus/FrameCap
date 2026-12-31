import XCTest
@testable import FrameCap

final class BestFramesTests: XCTestCase {
    func testPicksBestOfSimilarFrames() {
        // 前三張相隔不到 0.5 秒，只留最好的；沒有臉的不推薦
        XCTAssertEqual(BestFrames.pick(times: [0, 0.1, 0.2, 1, 2, 3], scores: [0.7, 0.9, 0.8, nil, 0.2, 0.1]), [1])
        XCTAssertEqual(BestFrames.pick(times: [0, 1, 2, 3], scores: [0.9, 0.1, 0.8, 0.2]), [0, 2])
    }

    func testLimitsPicks() {
        XCTAssertEqual(BestFrames.pick(times: (0..<100).map(Double.init), scores: Array(repeating: 0.5, count: 100)).count, 20)
        XCTAssertEqual(BestFrames.pick(times: [0], scores: [0.1]), [0])
        XCTAssertEqual(BestFrames.pick(times: [0, 1], scores: [nil, nil]), [])
        XCTAssertEqual(BestFrames.pick(times: [], scores: []), [])
    }

    func testMainFaceIsClearestNotLargest() {
        XCTAssertEqual(BestFrames.mainFace([(0.4, 0.1), (0.2, 0.7)]), 1)   // 前景模糊的大臉
        XCTAssertEqual(BestFrames.mainFace([(0.4, 0.5), (0.05, 0.9)]), 0)  // 遠處的人太小
        XCTAssertNil(BestFrames.mainFace([]))
    }

    func testClosedEyes() {
        func eye(height: Double, tilt: Double) -> [CGPoint] {
            let half = height / 2
            let outline: [(Double, Double)] = [(-10, 0), (-4, half), (4, half), (10, 0), (4, -half), (-4, -half)]
            return outline.map { x, y in
                CGPoint(x: x * cos(tilt) - y * sin(tilt), y: x * sin(tilt) + y * cos(tilt))
            }
        }
        for tilt in [0, 0.6, -1.2] {
            XCTAssertFalse(BestFrames.isClosed(eye(height: 6, tilt: tilt)))
            XCTAssertTrue(BestFrames.isClosed(eye(height: 1, tilt: tilt)))
        }
        XCTAssertFalse(BestFrames.isClosed([]))
    }

    @MainActor
    func testSelectAllFollowsFilter() {
        let frames = (0..<3).map { CapturedFrame(id: UUID(), url: .temporaryDirectory, seconds: Double($0)) }
        let model = ResultViewerModel(result: ExtractionResult(directory: .temporaryDirectory, frames: frames, failedCount: 0))
        model.toggle(frames[0].id)
        model.recommended = [frames[1].id]
        model.showsRecommendedOnly = true
        XCTAssertEqual(model.visibleFrames.map(\.id), [frames[1].id])
        XCTAssertFalse(model.isAllSelected)
        model.toggleSelectAll()
        XCTAssertEqual(model.selected, [frames[0].id, frames[1].id])
        XCTAssertTrue(model.isAllSelected)
        model.toggleSelectAll()
        XCTAssertEqual(model.selected, [frames[0].id])
    }
}
