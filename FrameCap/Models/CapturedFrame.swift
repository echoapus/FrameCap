import Foundation

struct CapturedFrame: Identifiable, Sendable {
    let id: UUID
    let url: URL
    let seconds: Double
}

struct ExtractionResult: Sendable {
    let directory: URL
    var frames: [CapturedFrame]
    var failedCount: Int
    var skippedCount = 0
}
