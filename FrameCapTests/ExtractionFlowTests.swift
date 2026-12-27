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

        app.open(SourceVideo(url: url, start: 0, lastFrame: 89.0 / 30, pixelSize: size))
        try await screenshot("2-editor")

        app.session?.config.mode = .count(500)
        app.session?.config.watermark = true
        app.startCapture()
        try await screenshot("3-capturing", settle: .seconds(1))
        try await wait(300) { app.path.last != .capturing }
        XCTAssertNil(app.notice)
        let result = try XCTUnwrap(app.session?.result)
        XCTAssertEqual(result.frames.count, 500)
        guard result.frames.count == 500 else { return }
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertEqual(try XCTUnwrap(result.frames.last).seconds, 89.0 / 30, accuracy: 0.001)

        let model = ResultViewerModel(result: result)
        for index in [1, 4, 5] { model.toggle(result.frames[index].id) }
        show(NavigationStack { ResultViewerScreen(model: model) }.environment(app))
        try await screenshot("4-result")
        show(FullScreenPagerView(model: model, initialID: result.frames[4].id))
        try await screenshot("5-fullscreen")

        app.discardResult()
        await app.cleanup?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: result.directory.path))
        XCTAssertEqual(app.path, [.editor])
        show(RootView().environment(app).dynamicTypeSize(.accessibility3))
        try await screenshot("6-editor-large-text")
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
        try await wait(30) { !FileManager.default.fileExists(atPath: request.path) }
    }

    @MainActor
    private func makeVideo(at url: URL, size: CGSize, frames: Int) async throws {
        let width = Int(size.width), height = Int(size.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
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
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { done in writer.finishWriting { done.resume() } }
        XCTAssertEqual(writer.status, .completed)
    }
}
