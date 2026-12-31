import CoreGraphics
import Foundation
import Vision

enum Wallpaper {
    /// 符合比例的最大裁切範圍，中心盡量靠近 `center`（像素），不超出圖片。
    static func crop(_ image: CGSize, aspect: Double, center: CGPoint) -> CGRect {
        let width = min(image.width, image.height * aspect)
        let height = min(image.height, image.width / aspect)
        return CGRect(x: min(max(center.x - width / 2, 0), image.width - width),
                      y: min(max(center.y - height / 2, 0), image.height - height),
                      width: width, height: height)
    }

    /// 最大那張臉的中心（像素，原點在左上）；找不到臉時為圖片中心。
    @concurrent
    static func center(of image: CGImage) async -> CGPoint {
        let request = VNDetectFaceRectanglesRequest()
        do { try VNImageRequestHandler(cgImage: image).perform([request]) }
        catch { log("wallpaper face", error) }
        let face = request.results?.map(\.boundingBox).max { $0.height < $1.height }
        // Vision 的原點在左下
        return CGPoint(x: (face?.midX ?? 0.5) * Double(image.width),
                       y: (1 - (face?.midY ?? 0.5)) * Double(image.height))
    }

    /// `directory` 只用來暫存，存進「照片」後即刪除。
    @concurrent
    static func save(_ image: CGImage, crop: CGRect, in directory: URL) async throws(SaveError) {
        let url = directory.appending(path: "\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            guard let cropped = image.cropping(to: crop) else { throw ExtractionError.writeFailed }
            try FrameExtractionService.write(cropped, to: url)
        } catch {
            log("wallpaper", error)
            throw .failed
        }
        try await PhotoLibraryStore().save([url])
    }
}
