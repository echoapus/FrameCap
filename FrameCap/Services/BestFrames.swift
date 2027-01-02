import CoreGraphics
import Vision

/// 找出臉部清楚、沒閉眼的畫格。只供推薦，不刪除也不勾選；分析全在裝置上進行。
enum BestFrames {
    /// 同時評分的張數上限，避免和抽格搶記憶體。
    static let maxConcurrent = 2

    /// 邊抽邊評：`frames` 每送來一張就排入評分，全部評完後才一起比較。
    @concurrent
    static func find(in frames: AsyncStream<CapturedFrame>) async -> Set<CapturedFrame.ID> {
        let loader = ImageLoader()
        return await find(in: frames) { frame in
            let image = await loader.load(frame.url, maxPixel: 1920)
            return image.flatMap { image in autoreleasepool { score(image) } }
        }
    }

    @concurrent
    static func find(in frames: AsyncStream<CapturedFrame>,
                     scoring: @escaping @Sendable (CapturedFrame) async -> Float?) async -> Set<CapturedFrame.ID> {
        await withTaskGroup(of: (Int, Float?).self) { group in
            var received: [CapturedFrame] = []
            var scores: [Float?] = []
            for await frame in frames {
                if received.count >= maxConcurrent, let (index, score) = await group.next() { scores[index] = score }
                let index = received.count
                received.append(frame)
                scores.append(nil)
                group.addTask { (index, await scoring(frame)) }
            }
            for await (index, score) in group { scores[index] = score }
            guard !Task.isCancelled else { return [] }
            return Set(pick(times: received.map(\.seconds), scores: scores).map { received[$0].id })
        }
    }

    /// 依分數由高到低挑選。分數只適合同一支影片內互相比較，所以取中位數以上，不設固定門檻。
    /// shortcut: 以相隔 0.5 秒代表「畫面不同」，並假設只有一位主角；要支援多人舞台時改為比對人臉。
    static func pick(times: [Double], scores: [Float?]) -> [Int] {
        let ranked = scores.indices.filter { scores[$0] != nil }.sorted { scores[$0]! > scores[$1]! }
        let limit = max(5, times.count / 5)
        var picked: [Int] = []
        for index in ranked.prefix((ranked.count + 1) / 2) where picked.count < limit {
            if picked.allSatisfy({ abs(times[$0] - times[index]) >= 0.5 }) { picked.append(index) }
        }
        return picked.sorted()
    }

    /// shortcut: 0.12 是保守的初始值，只排除很明顯的閉眼；以實機直拍測試後再調整。
    static func isClosed(_ eye: [CGPoint]) -> Bool {
        // 以最遠兩點為眼睛的長軸，頭歪著也量得準
        var width = 0.0, axis = CGVector.zero
        for a in eye {
            for b in eye where hypot(b.x - a.x, b.y - a.y) > width {
                width = hypot(b.x - a.x, b.y - a.y)
                axis = CGVector(dx: (b.x - a.x) / width, dy: (b.y - a.y) / width)
            }
        }
        guard width > 0 else { return false }
        let heights = eye.map { $0.y * axis.dx - $0.x * axis.dy }
        return (heights.max()! - heights.min()!) / width < 0.12
    }

    /// 主角是最清楚的臉，不是最大的：前景常有別人模糊的大臉。
    /// shortcut: 高度不到最大臉 1/3 的不算，避免選到遠處的人；要固定同一位時改為比對人臉。
    static func mainFace(_ faces: [(height: Double, quality: Float)]) -> Int? {
        let tallest = faces.map(\.height).max() ?? 0
        return faces.indices.filter { faces[$0].height * 3 >= tallest }.max { faces[$0].quality < faces[$1].quality }
    }

    static func mainFace(in handler: VNImageRequestHandler) throws -> VNFaceObservation? {
        let request = VNDetectFaceCaptureQualityRequest()
        try handler.perform([request])
        let faces = request.results ?? []
        return mainFace(faces.map { ($0.boundingBox.height, $0.faceCaptureQuality ?? 0) }).map { faces[$0] }
    }

    /// 主角臉部的拍攝品質；沒有臉或明顯閉眼時為 nil。
    private static func score(_ image: CGImage) -> Float? {
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            guard let face = try mainFace(in: handler), let score = face.faceCaptureQuality else { return nil }

            // 臉太小時眼睛輪廓不可靠，不判斷閉眼
            let size = CGSize(width: image.width, height: image.height)
            guard face.boundingBox.width * size.width >= 80 else { return score }
            let landmarks = VNDetectFaceLandmarksRequest()
            landmarks.inputFaceObservations = [face]
            try handler.perform([landmarks])
            guard let eyes = landmarks.results?.first?.landmarks,
                  let left = eyes.leftEye, let right = eyes.rightEye else { return score }
            let closed = isClosed(left.pointsInImage(imageSize: size)) && isClosed(right.pointsInImage(imageSize: size))
            return closed ? nil : score
        } catch {
            log("face", error)
            return nil
        }
    }
}
