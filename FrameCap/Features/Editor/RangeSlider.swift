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
    private let touchPadding: CGFloat = 20
    private let height: CGFloat = 52

    var body: some View {
        GeometryReader { geometry in
            let usableWidth = max(geometry.size.width - handleWidth, 1)
            let lowerX = xPosition(for: range.lowerBound, usableWidth: usableWidth)
            let upperX = xPosition(for: range.upperBound, usableWidth: usableWidth)
            let playheadX = xPosition(for: playhead, usableWidth: usableWidth)
            let midPoint = (bounds.lowerBound + bounds.upperBound) / 2
            let overlapping = upperX - lowerX < handleWidth
            // 拖曳中的把手永遠在上層
            let lowerOnTop = isDraggingLower || (!isDraggingUpper && overlapping && range.upperBound > midPoint)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(0.1))
                    .overlay {
                        Canvas { context, size in
                            for x in stride(from: handleWidth, to: size.width - handleWidth, by: 8) {
                                let tick = CGRect(x: x, y: size.height * 0.35, width: 1.5, height: size.height * 0.3)
                                context.fill(Path(tick), with: .color(.white.opacity(0.25)))
                            }
                        }
                    }

                Rectangle()
                    .fill(Color.accentColor.opacity(0.2))
                    .overlay(alignment: .top) { Color.accentColor.frame(height: 3) }
                    .overlay(alignment: .bottom) { Color.accentColor.frame(height: 3) }
                    .frame(width: max(upperX - lowerX, 0))
                    .offset(x: lowerX)

                // 播放頭指示線
                if playhead >= range.lowerBound && playhead <= range.upperBound {
                    Capsule()
                        .fill(.white)
                        .frame(width: 3)
                        .offset(x: playheadX - 1.5)
                        .allowsHitTesting(false)
                }

                // 觸控範圍只往外側加寬到 44 pt，兩個把手靠近時仍各自抓得到
                handleView(systemName: "chevron.left", isLower: true)
                    .padding(.leading, touchPadding)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel("起點")
                    .accessibilityValue(formattedSeconds(range.lowerBound))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: moveLower(by: 0.1)
                        case .decrement: moveLower(by: -0.1)
                        @unknown default: break
                        }
                    }
                    .accessibilityAction(named: "前進 10 秒") { moveLower(by: 10) }
                    .accessibilityAction(named: "後退 10 秒") { moveLower(by: -10) }
                    .position(x: lowerX - touchPadding / 2, y: geometry.size.height / 2)
                    .zIndex(lowerOnTop ? 1 : 0)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isLowerGestureActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                guard !isDraggingUpper else { return }
                                let originX = lowerStartX ?? lowerX
                                if lowerStartX == nil {
                                    lowerStartX = lowerX
                                }
                                let targetX = originX + value.translation.width
                                let clamped = clampedLower(timeValue(for: targetX, usableWidth: usableWidth))
                                range = clamped...range.upperBound
                                if !isDraggingLower {
                                    isDraggingLower = true
                                    onDragStart(clamped)
                                } else {
                                    onDragChange(clamped)
                                }
                            }
                    )
                    .onChange(of: isLowerGestureActive) { _, active in
                        if !active, isDraggingLower {
                            lowerStartX = nil
                            isDraggingLower = false
                            onDragEnd(range.lowerBound)
                        }
                    }

                handleView(systemName: "chevron.right", isLower: false)
                    .padding(.trailing, touchPadding)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel("終點")
                    .accessibilityValue(formattedSeconds(range.upperBound))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: moveUpper(by: 0.1)
                        case .decrement: moveUpper(by: -0.1)
                        @unknown default: break
                        }
                    }
                    .accessibilityAction(named: "前進 10 秒") { moveUpper(by: 10) }
                    .accessibilityAction(named: "後退 10 秒") { moveUpper(by: -10) }
                    .position(x: upperX + touchPadding / 2, y: geometry.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isUpperGestureActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                guard !isDraggingLower else { return }
                                let originX = upperStartX ?? upperX
                                if upperStartX == nil {
                                    upperStartX = upperX
                                }
                                let targetX = originX + value.translation.width
                                let clamped = clampedUpper(timeValue(for: targetX, usableWidth: usableWidth))
                                range = range.lowerBound...clamped
                                if !isDraggingUpper {
                                    isDraggingUpper = true
                                    onDragStart(clamped)
                                } else {
                                    onDragChange(clamped)
                                }
                            }
                    )
                    .onChange(of: isUpperGestureActive) { _, active in
                        if !active, isDraggingUpper {
                            upperStartX = nil
                            isDraggingUpper = false
                            onDragEnd(range.upperBound)
                        }
                    }
            }
        }
        .frame(height: height)
        // 畫面邊距 16 pt，再留 4 pt 才容得下把手外側 20 pt 的觸控範圍
        .padding(.horizontal, 4)
    }

    private func handleView(systemName: String, isLower: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: isLower ? 10 : 0,
            bottomLeadingRadius: isLower ? 10 : 0,
            bottomTrailingRadius: isLower ? 0 : 10,
            topTrailingRadius: isLower ? 0 : 10,
            style: .continuous
        )
            .fill(Color.accentColor)
            .frame(width: handleWidth, height: height)
            .overlay {
                Image(systemName: systemName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
            }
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

    private func moveLower(by seconds: Double) {
        let value = clampedLower(range.lowerBound + seconds)
        range = value...range.upperBound
        onDragStart(value)
        onDragEnd(value)
    }

    private func moveUpper(by seconds: Double) {
        let value = clampedUpper(range.upperBound + seconds)
        range = range.lowerBound...value
        onDragStart(value)
        onDragEnd(value)
    }

    private func clampedLower(_ candidate: Double) -> Double {
        let clamped = min(max(candidate, bounds.lowerBound), range.upperBound)
        return abs(clamped - range.upperBound) < 1e-9 ? range.upperBound : clamped
    }

    private func clampedUpper(_ candidate: Double) -> Double {
        let clamped = max(min(candidate, bounds.upperBound), range.lowerBound)
        return abs(clamped - range.lowerBound) < 1e-9 ? range.lowerBound : clamped
    }

    private func formattedSeconds(_ seconds: Double) -> String {
        let ms = (seconds * 1000).rounded()
        let rest = String(localized: "\(ms.truncatingRemainder(dividingBy: 60_000) / 1000, specifier: "%.3f") 秒")
        return ms < 60_000 ? rest : String(localized: "\((ms / 60_000).rounded(.down), specifier: "%.0f") 分 \(rest)")
    }
}
