import AVFoundation
import SwiftUI
import XCTest
@testable import FrameCap

/// 用現場產生的影片走完整個抽取流程；CI 設定 SCREENSHOT_DIR 時另外請主機截圖。
final class ExtractionFlowTests: XCTestCase {
    @MainActor
    func testExtractsFramesFromRealVideo() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let size = CGSize(width: 3840, height: 2160)
        try await makeVideo(at: url, size: size, frames: 90)

        let app = AppModel()
        show(RootView().environment(app))
        try await screenshot("1-picker")

        app.open(SourceVideo(url: url, start: 0, lastFrame: 2.999, pixelSize: size, fps: 30))
        try await screenshot("2-editor")

        app.session?.config.mode = .count(500)
        app.session?.config.watermark = true
        app.startCapture()
        try await screenshot("3-capturing", settle: .seconds(1))
        try await wait(300) { app.path.last != .capturing }
        XCTAssertNil(app.notice)
        let result = try XCTUnwrap(app.session?.result)
        // 影片只有 90 格，其餘 410 次取樣都是重複
        XCTAssertEqual(result.frames.count, 90)
        guard result.frames.count == 90 else { return }
        XCTAssertEqual(result.skippedCount, 410)
        XCTAssertEqual(app.done, 500)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertEqual(try XCTUnwrap(result.frames.last).seconds, 89.0 / 30, accuracy: 0.001)

        let model = ResultViewerModel(result: result, recommendation: app.session?.recommendation)
        for index in [1, 4, 5] { model.toggle(result.frames[index].id) }
        show(NavigationStack { ResultViewerScreen(model: model) }.environment(app))
        // 測試影片沒有人臉，只確認分析會結束
        try await wait(120) { model.recommended != nil }
        XCTAssertEqual(model.recommended, [])
        try await screenshot("4-result")
        model.recommended = Set([4, 20, 40].map { result.frames[$0].id })
        try await screenshot("8-recommended")
        model.showsRecommendedOnly = true
        try await screenshot("9-recommended-only")
        model.showsRecommendedOnly = false
        show(FullScreenPagerView(model: model, initialID: result.frames[4].id).environment(app))
        try await screenshot("5-fullscreen")

        show(WallpaperScreen(frame: result.frames[40]))
        try await screenshot("12-wallpaper", settle: .seconds(4))

        app.discardResult()
        await app.cleanup?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: result.directory.path))
        XCTAssertEqual(app.path, [.editor])
        show(RootView().environment(app).dynamicTypeSize(.accessibility3))
        try await screenshot("6-editor-large-text")

        app.session?.config.mode = .interval(5.0 / 30)
        app.session?.config.usesFrames = true
        show(RootView().environment(app))
        try await screenshot("7-editor-frames")
    }

    /// 23.976 fps 的畫格邊界不是 1/90000 秒的整數倍，最容易取到前一格。
    @MainActor
    func testEveryFrameIntervalReturnsEachFrameOnce() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let size = CGSize(width: 320, height: 240)
        try await makeVideo(at: url, size: size, frames: 48, frameDuration: CMTime(value: 1001, timescale: 24_000))

        let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first
        let (range, rate) = try await XCTUnwrap(track).load(.timeRange, .nominalFrameRate)
        let fps = try XCTUnwrap(VideoImportService.frameRate(rate))
        let video = SourceVideo(url: url, start: 0, lastFrame: range.end.seconds - 0.001, pixelSize: size, fps: fps)
        let config = CaptureConfig(range: 0...video.lastFrame, mode: .interval(1 / fps))
        let result = try await FrameExtractionService().extract(video, config) { _ in }
        defer { TempFiles.remove(result.directory) }
        XCTAssertEqual(result.frames.count, 48)
        XCTAssertEqual(result.skippedCount, 0)
        XCTAssertEqual(result.failedCount, 0)

        // 只抽 3 張後細抽中間那張：前後各補 11 格，不重複，畫面停在原本那一格
        let sparse = try await FrameExtractionService().extract(
            video, CaptureConfig(range: 0...video.lastFrame, mode: .count(3))) { _ in }
        defer { TempFiles.remove(sparse.directory) }
        let model = ResultViewerModel(result: sparse)
        let middle = sparse.frames[1]
        model.activeFrameID = middle.id
        show(FullScreenPagerView(model: model, initialID: middle.id).environment(AppModel()))
        try await screenshot("10-refine")
        model.showsRecommendedOnly = true
        model.recommended = [middle.id]
        model.refine(around: middle, video: video, watermark: false)
        await model.refineTask?.value
        try await screenshot("11-refined")
        XCTAssertFalse(model.refineFailed)
        XCTAssertNil(model.refineProgress)
        XCTAssertFalse(model.showsRecommendedOnly)
        XCTAssertEqual(model.activeFrameID, middle.id)
        XCTAssertEqual(model.result.frames.count, 25)
        let near = model.result.frames.map(\.seconds).filter { abs($0 - middle.seconds) < 0.5 }
        XCTAssertEqual(near.count, 23)
        for (a, b) in zip(near, near.dropFirst()) { XCTAssertEqual(b - a, 1 / fps, accuracy: 0.001) }
        for frame in model.result.frames {
            XCTAssertTrue(frame.url.path.hasPrefix(sparse.directory.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: frame.url.path))
        }
    }

    @MainActor
    private func wait(_ seconds: Double, until done: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(seconds)
        while !done() {
            guard Date.now < deadline else { throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "Timed out"]) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @MainActor
    private func show(_ view: some View) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.windows.first?.rootViewController = UIHostingController(rootView: view)
    }

    @MainActor
    private func screenshot(_ name: String, settle: Duration = .seconds(2)) async throws {
        guard let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try await Task.sleep(for: settle)
        let request = URL(filePath: directory).appending(path: "\(name).request")
        try Data().write(to: request)
        // CI 的 Mac 忙碌時，截圖可能超過 30 秒
        try await wait(120) { !FileManager.default.fileExists(atPath: request.path) }
    }

    @MainActor
    private func makeVideo(at url: URL, size: CGSize, frames: Int,
                           frameDuration: CMTime = CMTime(value: 1, timescale: 30)) async throws {
        let width = Int(size.width), height = Int(size.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.mediaTimeScale = frameDuration.timescale
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<frames {
            try await wait(30) { input.isReadyForMoreMediaData }
            var created: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &created)
            let buffer = try XCTUnwrap(created)
            CVPixelBufferLockBaseAddress(buffer, [])
            let context = try XCTUnwrap(CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            let progress = CGFloat(index) / CGFloat(frames)
            context.setFillColor(UIColor(hue: 0.52 + progress * 0.4, saturation: 0.55, brightness: 0.75, alpha: 1).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            context.setFillColor(UIColor.white.cgColor)
            context.fillEllipse(in: CGRect(x: progress * (size.width - 800), y: 680, width: 800, height: 800))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTimeMultiply(frameDuration, multiplier: Int32(index))) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        // 影格沒有長度資訊，明確指定結尾，最後一格才有完整長度
        writer.endSession(atSourceTime: CMTimeMultiply(frameDuration, multiplier: Int32(frames)))
        await withCheckedContinuation { done in writer.finishWriting { done.resume() } }
        XCTAssertEqual(writer.status, .completed)
    }
}
