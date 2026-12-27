import SwiftUI

@MainActor
struct RangeSlider: View {
    @Binding var range: ClosedRange<Double>
    let bounds: ClosedRange<Double>
    let playhead: Double
    let onDragStart: (Double) -> Void
    let onDragChange: (Double) -> Void
    let onDragEnd: (Double) -> Void

    @State private var isDraggingLower = false
    @State private var isDraggingUpper = false

    private let handleWidth: CGFloat = 24
    private let trackHeight: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            let usableWidth = max(geometry.size.width - handleWidth, 1)
            let lowerX = xPosition(for: range.lowerBound, usableWidth: usableWidth)
            let upperX = xPosition(for: range.upperBound, usableWidth: usableWidth)
            let playheadX = xPosition(for: playhead, usableWidth: usableWidth)
            let midPoint = (bounds.lowerBound + bounds.upperBound) / 2
            let lowerOnTop = range.lowerBound == range.upperBound && range.upperBound > midPoint

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: trackHeight)
                    .padding(.horizontal, handleWidth / 2)

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(upperX - lowerX, 0), height: trackHeight)
                    .offset(x: lowerX)

                // 播放頭指示線
                if playhead >= range.lowerBound && playhead <= range.upperBound {
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 2, height: 24)
                        .offset(x: playheadX - 1)
                        .allowsHitTesting(false)
                }

                handleView(systemName: "chevron.left")
                    .position(x: lowerX, y: geometry.size.height / 2)
                    .zIndex(lowerOnTop ? 1 : 0)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clamped = min(
                                    max(timeValue(for: value.location.x, usableWidth: usableWidth), bounds.lowerBound),
                                    range.upperBound
                                )
                                range = clamped...range.upperBound
                                if !isDraggingLower {
                                    isDraggingLower = true
                                    onDragStart(clamped)
                                } else {
                                    onDragChange(clamped)
                                }
                            }
                            .onEnded { value in
                                let clamped = min(
                                    max(timeValue(for: value.location.x, usableWidth: usableWidth), bounds.lowerBound),
                                    range.upperBound
                                )
                                range = clamped...range.upperBound
                                isDraggingLower = false
                                onDragEnd(clamped)
                            }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("起點")
                    .accessibilityValue(formattedSeconds(range.lowerBound))
                    .accessibilityAdjustableAction { direction in
                        let step = 0.1
                        let next: Double
                        switch direction {
                        case .increment:
                            next = min(range.lowerBound + step, range.upperBound)
                        case .decrement:
                            next = max(range.lowerBound - step, bounds.lowerBound)
                        @unknown default:
                            return
                        }
                        range = next...range.upperBound
                        onDragStart(next)
                        onDragEnd(next)
                    }

                handleView(systemName: "chevron.right")
                    .position(x: upperX, y: geometry.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clamped = max(
                                    min(timeValue(for: value.location.x, usableWidth: usableWidth), bounds.upperBound),
                                    range.lowerBound
                                )
                                range = range.lowerBound...clamped
                                if !isDraggingUpper {
                                    isDraggingUpper = true
                                    onDragStart(clamped)
                                } else {
                                    onDragChange(clamped)
                                }
                            }
                            .onEnded { value in
                                let clamped = max(
                                    min(timeValue(for: value.location.x, usableWidth: usableWidth), bounds.upperBound),
                                    range.lowerBound
                                )
                                range = range.lowerBound...clamped
                                isDraggingUpper = false
                                onDragEnd(clamped)
                            }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("終點")
                    .accessibilityValue(formattedSeconds(range.upperBound))
                    .accessibilityAdjustableAction { direction in
                        let step = 0.1
                        let next: Double
                        switch direction {
                        case .increment:
                            next = min(range.upperBound + step, bounds.upperBound)
                        case .decrement:
                            next = max(range.upperBound - step, range.lowerBound)
                        @unknown default:
                            return
                        }
                        range = range.lowerBound...next
                        onDragStart(next)
                        onDragEnd(next)
                    }
            }
        }
        .frame(height: 44)
    }

    private func handleView(systemName: String) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.accentColor)
            .frame(width: handleWidth, height: 34)
            .overlay {
                Image(systemName: systemName)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
            }
            .shadow(radius: 1, y: 1)
    }

    private func xPosition(for value: Double, usableWidth: CGFloat) -> CGFloat {
        let total = bounds.upperBound - bounds.lowerBound
        guard total > 0 else { return handleWidth / 2 }
        let ratio = min(max((value - bounds.lowerBound) / total, 0), 1)
        return handleWidth / 2 + CGFloat(ratio) * usableWidth
    }

    private func timeValue(for x: CGFloat, usableWidth: CGFloat) -> Double {
        let total = bounds.upperBound - bounds.lowerBound
        guard total > 0 else { return bounds.lowerBound }
        let ratio = min(max(Double((x - handleWidth / 2) / usableWidth), 0), 1)
        return bounds.lowerBound + ratio * total
    }

    private func formattedSeconds(_ seconds: Double) -> String {
        String(format: "%.1f 秒", seconds)
    }
}
