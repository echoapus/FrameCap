import UIKit

struct WatermarkRenderer {
    func draw(_ seconds: Double, on image: CGImage) throws -> CGImage {
        let size = CGSize(width: image.width, height: image.height)
        let shortSide = min(size.width, size.height)
        let padding = shortSide * 0.012
        let margin = shortSide * 0.02
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        let text = Timecode.string(seconds) as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: shortSide * 0.035, weight: .regular),
            .foregroundColor: UIColor.white
        ]
        let label = text.size(withAttributes: attributes)
        let origin = CGPoint(x: size.width - margin - padding - label.width,
                             y: size.height - margin - padding - label.height)
        let background = CGRect(origin: origin, size: label).insetBy(dx: -padding, dy: -padding)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let output = renderer.image { context in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
            context.cgContext.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
            UIBezierPath(roundedRect: background, cornerRadius: shortSide * 0.008).fill()
            text.draw(at: origin, withAttributes: attributes)
        }
        guard let result = output.cgImage else { throw ExtractionError.writeFailed }
        return result
    }
}

enum Timecode {
    static func string(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "00:00:00.000" }
        let ms = Int((min(s, 359_999.999) * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d",
                      ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}
