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
    @State private var lowerStartX: CGFloat?
    @State private var upperStartX: CGFloat?
    @GestureState private var isLowerGestureActive = false
    @GestureState private var isUpperGestureActive = false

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
                            .updating($isLowerGestureActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                let originX = lowerStartX ?? lowerX
                                if lowerStartX == nil {
                                    lowerStartX = lowerX
                                }
                                let targetX = originX + value.translation.width
                                let clamped = min(
                                    max(timeValue(for: targetX, usableWidth: usableWidth), bounds.lowerBound),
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
                                let originX = lowerStartX ?? lowerX
                                let targetX = originX + value.translation.width
                                let clamped = min(
                                    max(timeValue(for: targetX, usableWidth: usableWidth), bounds.lowerBound),
                                    range.upperBound
                                )
                                range = clamped...range.upperBound
                                lowerStartX = nil
                                isDraggingLower = false
                                onDragEnd(clamped)
                            }
                    )
                    .onChange(of: isLowerGestureActive) { _, active in
                        if !active, isDraggingLower {
                            lowerStartX = nil
                            isDraggingLower = false
                            onDragEnd(range.lowerBound)
                        }
                    }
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
                        let value = abs(next - range.upperBound) < 1e-9 ? range.upperBound : next
                        range = value...range.upperBound
                        onDragStart(value)
                        onDragEnd(value)
                    }

                handleView(systemName: "chevron.right")
                    .position(x: upperX, y: geometry.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isUpperGestureActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                let originX = upperStartX ?? upperX
                                if upperStartX == nil {
                                    upperStartX = upperX
                                }
                                let targetX = originX + value.translation.width
                                let clamped = max(
                                    min(timeValue(for: targetX, usableWidth: usableWidth), bounds.upperBound),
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
                                let originX = upperStartX ?? upperX
                                let targetX = originX + value.translation.width
                                let clamped = max(
                                    min(timeValue(for: targetX, usableWidth: usableWidth), bounds.upperBound),
                                    range.lowerBound
                                )
                                range = range.lowerBound...clamped
                                upperStartX = nil
                                isDraggingUpper = false
                                onDragEnd(clamped)
                            }
                    )
                    .onChange(of: isUpperGestureActive) { _, active in
                        if !active, isDraggingUpper {
                            upperStartX = nil
                            isDraggingUpper = false
                            onDragEnd(range.upperBound)
                        }
                    }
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
                        let value = abs(next - range.lowerBound) < 1e-9 ? range.lowerBound : next
                        range = range.lowerBound...value
                        onDragStart(value)
                        onDragEnd(value)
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
