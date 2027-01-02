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
                    // 不顯示取樣次數：重複的會略過，和最後的張數不同
                    Text("\(app.done * 100 / max(app.total, 1))%")
                        .font(.system(.largeTitle, design: .rounded).bold().monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(28)
                }
                .frame(width: verticalSizeClass == .compact ? 150 : 220, height: verticalSizeClass == .compact ? 150 : 220)
                .accessibilityElement(children: .combine)

                Text("正在截圖…")
                    .font(.headline)

                Text("取消後，已截的照片不會保留")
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
        .navigationTitle("截圖中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
    }
}
