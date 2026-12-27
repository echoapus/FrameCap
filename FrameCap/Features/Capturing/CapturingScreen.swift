import SwiftUI

@MainActor
struct CapturingScreen: View {
    @Environment(AppModel.self) private var app

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var progress: Double {
        Double(app.done) / Double(max(app.total, 1))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.12), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: progress)
                    VStack(spacing: 4) {
                        Text("\(app.done * 100 / max(app.total, 1))%")
                            .font(.system(.largeTitle, design: .rounded).bold().monospacedDigit())
                        Text("\(app.done) / \(app.total)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(28)
                }
                .frame(width: verticalSizeClass == .compact ? 150 : 220, height: verticalSizeClass == .compact ? 150 : 220)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("已處理 \(app.done) 張，共 \(app.total) 張")

                Text("正在擷取畫格…")
                    .font(.headline)

                Text("取消會捨棄已擷取的畫格")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .bottomAction {
            Button(role: .cancel) {
                app.cancelCapture()
            } label: {
                Text("取消")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .secondaryButton()
        }
        .navigationTitle("擷取中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
    }
}
