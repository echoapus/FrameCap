import AVFoundation
import PhotosUI
import SwiftUI

enum ImportError: Error { case loadFailed, unusable }

struct VideoImportService {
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
            let fps = rate.isFinite && rate > 0 ? Double(rate) : 30
            try Task.checkCancellation()
            return SourceVideo(url: movie.url, start: start,
                               lastFrame: max(start, end - 1 / fps), pixelSize: pixelSize)
        } catch {
            TempFiles.remove(movie.url)
            log("validate", error)
            try Task.checkCancellation()
            throw ImportError.unusable
        }
    }
}
