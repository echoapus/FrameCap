enum CaptureTimes {
    static let maxCount = 500
    static let minInterval = 0.1

    /// 0 代表設定無效；大於 `maxCount` 代表超過上限（間隔模式最多回傳 `maxCount + 1`）。
    static func count(_ mode: CaptureMode, in range: ClosedRange<Double>) -> Int {
        let length = range.upperBound - range.lowerBound
        guard length.isFinite else { return 0 }
        switch mode {
        case .count(let n):
            guard n >= 1 else { return 0 }
            return length == 0 ? 1 : n
        case .interval(let seconds):
            guard seconds.isFinite, seconds >= minInterval else { return 0 }
            // 1e-6：避免 0.3 / 0.1 因浮點誤差少一張。
            let steps = (length / seconds + 1e-6).rounded(.down)
            // 先夾限再轉 Int：損毀影片的極大片長會讓 Int(_:) 當掉。
            return Int(min(steps, Double(maxCount))) + 1
        }
    }

    /// 設定無效或超過上限時回傳空陣列。
    static func times(_ mode: CaptureMode, in range: ClosedRange<Double>) -> [Double] {
        let n = count(mode, in: range)
        guard (1...maxCount).contains(n) else { return [] }
        let step: Double
        switch mode {
        case .count: step = (range.upperBound - range.lowerBound) / Double(max(n - 1, 1))
        case .interval(let seconds): step = seconds
        }
        return (0..<n).map { min(range.lowerBound + Double($0) * step, range.upperBound) }
    }
}
