import AVFoundation
import PhotosUI
import SwiftUI

enum ImportError: Error { case loadFailed, unusable }

struct VideoImportService {
    /// `nominalFrameRate` 是 Float；23.976 這類 n × 1000/1001 的誤差在長影片會累積到差一格，還原成精確值。
    static func frameRate(_ nominal: Float) -> Double? {
        guard nominal.isFinite, nominal > 0 else { return nil }
        let rate = Double(nominal), ntsc = (rate * 1.001).rounded() / 1.001
        return abs(ntsc - rate) < 1e-5 ? ntsc : rate
    }

    func load(_ item: PhotosPickerItem) async throws -> SourceVideo {
        try Task.checkCancellation()
        let movie: Movie
        do {
            guard let copy = try await item.loadTransferable(type: Movie.self) else {
                throw ImportError.loadFailed
            }
            movie = copy
        } catch {
            log("load", error)
            try Task.checkCancellation()
            throw ImportError.loadFailed
        }

        do {
            try Task.checkCancellation()
            let asset = AVURLAsset(url: movie.url)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw ImportError.unusable
            }
            let (range, rate, size, transform) = try await track.load(
                .timeRange, .nominalFrameRate, .naturalSize, .preferredTransform)
            let start = range.start.seconds
            let end = range.end.seconds
            let pixelSize = CGRect(origin: .zero, size: size).applying(transform).size
            guard start.isFinite, end.isFinite, end > start,
                  pixelSize.width.isFinite, pixelSize.width > 0,
                  pixelSize.height.isFinite, pixelSize.height > 0 else {
                throw ImportError.unusable
            }
            try Task.checkCancellation()
            return SourceVideo(url: movie.url, start: start,
                               // 終點本身已沒有畫格；退 1 毫秒仍落在最後一格內，不必用平均幀率估算
                               lastFrame: max(start, end - 0.001), pixelSize: pixelSize,
                               fps: Self.frameRate(rate))
        } catch {
            TempFiles.remove(movie.url)
            log("validate", error)
            try Task.checkCancellation()
            throw ImportError.unusable
        }
    }
}
