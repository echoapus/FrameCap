import SwiftUI

/// 黃底按鈕用黑字；停用時改用次要色，避免黑字落在灰底上。
struct PrimaryLabel: View {
    let title: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.black) : AnyShapeStyle(.secondary))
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
            background(.ultraThinMaterial, in: shape)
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
    func bottomAction(@ViewBuilder _ action: () -> some View) -> some View {
        safeAreaInset(edge: .bottom) {
            action()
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
