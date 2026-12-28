import SwiftUI

/// 黃底按鈕用黑字；停用時改用白字，疊在畫格上仍看得清楚。
struct PrimaryLabel: View {
    let title: LocalizedStringResource
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text(title)
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? .black : .white.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
    }
}

/// iOS 26 使用 Liquid Glass，iOS 18 使用材質背景與一般按鈕。
extension View {
    @ViewBuilder func glassSurface(in shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            // 材質在亮色畫格上會變淺，墊一層黑色讓白字看得清楚
            background(.black.opacity(0.4), in: shape).background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder func primaryButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent).controlSize(.large)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        }
    }

    @ViewBuilder func secondaryButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass).controlSize(.large)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        }
    }

    /// 主要操作固定在畫面底部，單手按得到。
    func bottomAction(isVisible: Bool = true, @ViewBuilder _ action: () -> some View) -> some View {
        safeAreaInset(edge: .bottom) {
            if isVisible {
                action()
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background {
                        LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
            }
        }
    }
}
