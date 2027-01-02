import SwiftUI

@main
struct FrameCapApp: App {
    @State private var app = AppModel()

    init() {
        TempFiles.removeAll()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                // 直接關閉 App 時也清掉，不必等下次開啟；已被系統暫停時收不到通知，由 init 補清
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    // 結果頁可能正在存到「照片」，刪掉來源會讓儲存失敗，留給下次啟動清
                    if app.path.last != .result { TempFiles.removeAll() }
                }
        }
    }
}

@MainActor
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack(
            path: Binding(
                get: { app.path },
                set: { app.systemNavigated(to: $0) }
            )
        ) {
            VideoPickerScreen()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .editor:
                        if let session = app.session {
                            EditorScreen(session: session)
                        }
                    case .capturing:
                        CapturingScreen()
                    case .result:
                        if let session = app.session, let result = session.result {
                            ResultViewerScreen(model: ResultViewerModel(result: result, recommendation: session.recommendation))
                        }
                    }
                }
        }
        // 提示掛在 NavigationStack 外層，避免在 Editor 等頁面時被覆蓋而看不到
        .alert(
            "提示",
            isPresented: Binding(
                get: { app.notice != nil },
                set: { if !$0 { app.notice = nil } }
            ),
            presenting: app.notice
        ) { _ in
            Button("確定", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}
