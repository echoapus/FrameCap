import Foundation

struct SourceVideo: Sendable {
    let url: URL
    let start: Double
    let lastFrame: Double
    let pixelSize: CGSize
    var fps: Double?
}
