enum CaptureTimes {
    static let maxCount = 500
    static let minInterval = 0.001

    /// 0 代表設定無效；大於 `maxCount` 代表超過上限（間隔模式最多回傳 `maxCount + 1`）。
    static func count(_ mode: CaptureMode, in range: ClosedRange<Double>) -> Int {
        let length = range.upperBound - range.lowerBound
        guard length.isFinite else { return 0 }
        switch mode {
        case .count(let n):
            guard n >= 1 else { return 0 }
            return length == 0 && n <= maxCount ? 1 : n
        case .interval(let seconds):
            guard seconds.isFinite, seconds >= minInterval else { return 0 }
            // 1e-9：避免 0.3 / 0.1 因浮點誤差少一張，又不會把未滿的間隔算進去。
            let steps = (length / seconds + 1e-9).rounded(.down)
            // 先夾限再轉 Int：損毀影片的極大片長會讓 Int(_:) 當掉。
            return Int(min(steps, Double(maxCount))) + 1
        }
    }

    /// 重複的畫格會略過；以平均幀率估算實際張數。
    static func distinctCount(_ mode: CaptureMode, in range: ClosedRange<Double>, fps: Double?) -> Int {
        let planned = count(mode, in: range)
        guard let fps else { return planned }
        let available = count(.interval(1 / fps), in: range)
        return available > 0 ? min(planned, available) : planned
    }

    /// 前後 0.5 秒，搭配 `.interval(1 / fps)` 逐格取樣。對準每格中間，幀率或時間戳略有誤差也不會漏格。
    static func nearby(_ seconds: Double, fps: Double, in video: ClosedRange<Double>) -> ClosedRange<Double> {
        let half = 0.5 / fps
        let before = (min(0.5, max(seconds - video.lowerBound, 0)) * fps + 1e-6).rounded(.down)
        let lower = seconds - before / fps + half
        return lower...max(lower, min(seconds + 0.5 + half, video.upperBound))
    }

    /// 設定無效或超過上限時回傳空陣列。
    static func times(_ mode: CaptureMode, in range: ClosedRange<Double>) -> [Double] {
        let n = count(mode, in: range)
        guard (1...maxCount).contains(n) else { return [] }
        switch mode {
        case .count:
            guard n > 1 else { return [range.lowerBound] }
            let step = (range.upperBound - range.lowerBound) / Double(n - 1)
            // 最後一張直接用終點：49 * (1 / 49) 這類運算會略小於 1。
            return (0..<n - 1).map { range.lowerBound + Double($0) * step } + [range.upperBound]
        case .interval(let seconds):
            return (0..<n).map { min(range.lowerBound + Double($0) * seconds, range.upperBound) }
        }
    }
}
