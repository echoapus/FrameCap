import XCTest
@testable import FrameCap

final class AppModelTests: XCTestCase {
    @MainActor
    func testResultNavigation() async throws {
        let app = AppModel()
        let files = FileManager.default
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { TempFiles.remove(root) }
        let video = root.appending(path: "video.mov")
        let result = root.appending(path: "result")
        try Data().write(to: video)
        let source = SourceVideo(url: video, start: 0, lastFrame: 1, pixelSize: .zero)
        app.open(source)

        for save in [false, true] {
            try files.createDirectory(at: result, withIntermediateDirectories: false)
            app.path = [.editor, .capturing]
            app.session?.result = ExtractionResult(directory: result, frames: [], failedCount: 0)
            app.path = [.editor, .result]
            await app.cleanup?.value
            XCTAssertTrue(files.fileExists(atPath: video.path))
            XCTAssertTrue(files.fileExists(atPath: result.path))

            app.cancelCapture()
            await app.cleanup?.value
            XCTAssertEqual(app.path, [.editor, .result])
            XCTAssertTrue(files.fileExists(atPath: video.path))
            XCTAssertTrue(files.fileExists(atPath: result.path))

            app.systemNavigated(to: [.editor])
            await app.cleanup?.value
            XCTAssertEqual(app.path, [.editor, .result])
            XCTAssertTrue(files.fileExists(atPath: video.path))
            XCTAssertTrue(files.fileExists(atPath: result.path))

            if save {
                app.close(savedCount: 1)
                XCTAssertNotNil(app.notice)
            } else {
                app.discardResult()
                app.close(savedCount: 1)
                XCTAssertNil(app.notice)
            }
            await app.cleanup?.value
            XCTAssertEqual(app.path, [.editor])
            XCTAssertTrue(files.fileExists(atPath: video.path))
            XCTAssertFalse(files.fileExists(atPath: result.path))
        }
    }

    @MainActor
    func testReturnToPicker() async throws {
        let app = AppModel()
        let video = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: video)
        app.open(SourceVideo(url: video, start: 0, lastFrame: 1, pixelSize: .zero))
        app.systemNavigated(to: [])
        await app.cleanup?.value
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: video.path))
    }
}
