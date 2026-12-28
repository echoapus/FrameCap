struct CaptureConfig: Sendable {
    var range: ClosedRange<Double>
    var mode: CaptureMode = .count(10)
    var watermark = false
    /// 間隔以「格」輸入；`mode` 仍存換算後的秒數。
    var usesFrames = false
}
