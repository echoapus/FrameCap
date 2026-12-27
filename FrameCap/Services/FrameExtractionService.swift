import AVFoundation
import ImageIO
import UniformTypeIdentifiers

enum ExtractionError: Error { case invalidConfig, writeFailed, interrupted, allFailed }

struct FrameExtractionService {
    static func hasSpace(for size: CGSize, count: Int) -> Bool {
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        guard let capacity = try? URL.temporaryDirectory.resourceValues(forKeys: [key])
            .volumeAvailableCapacityForImportantUsage else { return true }
        // 圖庫會再複製一份，另保留 200 MB。
        let required = Double(size.width) * Double(size.height) * 0.5 * Double(count) * 2 + 200_000_000
        return Double(capacity) >= required
    }

    @concurrent
    func extract(_ video: SourceVideo, _ config: CaptureConfig,
                 onProgress: @MainActor @Sendable (Int) -> Void) async throws -> ExtractionResult {
        let times = CaptureTimes.times(config.mode, in: config.range)
        guard !times.isEmpty else { throw ExtractionError.invalidConfig }

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video.url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        generator.dynamicRangePolicy = .forceSDR

        let dir: URL
        do { dir = try TempFiles.newRunDirectory() }
        catch { log("run directory", error); throw ExtractionError.writeFailed }
        do {
            var frames: [CapturedFrame] = []
            var failed = 0
            for (i, t) in times.enumerated() {
                try Task.checkCancellation()
                do {
                    let (image, actual) = try await generator.image(
                        at: CMTime(seconds: t, preferredTimescale: 90_000))
                    try Task.checkCancellation()
                    let url = dir.appending(path: "\(UUID().uuidString).jpg")
                    try autoreleasepool {
                        try write(config.watermark
                                  ? WatermarkRenderer().draw(actual.seconds, on: image) : image, to: url)
                    }
                    frames.append(CapturedFrame(id: UUID(), url: url, seconds: actual.seconds))
                } catch let error as AVError
                    where [.operationInterrupted, .mediaServicesWereReset].contains(error.code) {
                    log("decode", error)
                    throw ExtractionError.interrupted
                } catch where error is CancellationError || error is ExtractionError {
                    throw error
                } catch {
                    log("decode", error)
                    failed += 1
                }
                await onProgress(i + 1)
            }
            guard !frames.isEmpty else { throw ExtractionError.allFailed }
            return ExtractionResult(directory: dir, frames: frames, failedCount: failed)
        } catch {
            TempFiles.remove(dir)
            throw error
        }
    }

    private func write(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ExtractionError.writeFailed
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExtractionError.writeFailed }
    }
}
