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

            Button("取消", role: .cancel) {
                app.cancelCapture()
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .navigationTitle("抽取中")
        .navigationBarBackButtonHidden(true)
    }
}
