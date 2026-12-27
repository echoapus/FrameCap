struct CaptureConfig: Sendable {
    var range: ClosedRange<Double>
    var mode: CaptureMode = .count(10)
    var watermark = false
}
