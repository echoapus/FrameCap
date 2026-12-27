import SwiftUI

@MainActor
struct CapturingScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 24) {
            Text("正在抽取畫格…")
                .font(.headline)

            ProgressView(
                value: Double(app.done),
                total: Double(max(app.total, 1))
            )
            .frame(maxWidth: 280)

            Text("\(app.done) / \(app.total)")
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("已處理 \(app.done) 張，共 \(app.total) 張")

            Button("取消", role: .cancel) {
                app.cancelCapture()
            }
            .buttonStyle(.bordered)

            Text("取消會捨棄已抽取的畫格")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .navigationTitle("抽取中")
        .navigationBarBackButtonHidden(true)
    }
}
