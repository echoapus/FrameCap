import SwiftUI
import UIKit

extension View {
    func saveErrorAlert(_ error: Binding<SaveError?>) -> some View {
        modifier(SaveErrorAlert(error: error))
    }
}

private struct SaveErrorAlert: ViewModifier {
    @Binding var error: SaveError?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert(
            title,
            isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
            presenting: error
        ) { error in
            if error == .denied {
                Button("前往設定") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                Button("取消", role: .cancel) {}
            } else {
                Button("確定", role: .cancel) {}
            }
        } message: { error in
            Text(message(error))
        }
    }

    private var title: LocalizedStringKey {
        switch error {
        case .denied: "沒有「照片」權限"
        case .restricted: "無法存取「照片」"
        case .failed, .none: "儲存失敗"
        }
    }

    private func message(_ error: SaveError) -> LocalizedStringKey {
        switch error {
        case .denied: "需要「照片」加入權限才能儲存圖片，請前往「設定」開啟權限。"
        case .restricted: "此裝置限制存取「照片」，無法儲存圖片。"
        case .failed: "儲存失敗，請確認儲存空間足夠後再試。"
        }
    }
}
