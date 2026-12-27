import XCTest
@testable import FrameCap

final class EditorModelTests: XCTestCase {
    @MainActor
    func testUnplayableFileReportsPreviewFailure() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try Data("not a video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = EditorModel(video: SourceVideo(url: url, start: 0, lastFrame: 1, pixelSize: .zero))
        model.startObserving()
        defer { model.stopObserving() }
        for _ in 0..<100 where !model.previewFailed {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(model.previewFailed)
        XCTAssertFalse(model.isPlaying)
    }
}
