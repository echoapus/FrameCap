import PhotosUI
import SwiftUI

@MainActor
struct VideoPickerScreen: View {
    @Environment(AppModel.self) private var app
    @State private var selectedItem: PhotosPickerItem?
    @State private var isLoading = false
    @State private var importTask: Task<Void, Never>?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            if isLoading {
                ProgressView("正在載入影片…")
                Button("取消", role: .cancel) {
                    cancelImport()
                }
                .buttonStyle(.bordered)
            } else {
                Image(systemName: "film.stack")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text("選擇影片以抽取畫格")
                    .font(.headline)

                PhotosPicker(
                    selection: $selectedItem,
                    matching: .videos,
                    preferredItemEncoding: .current
                ) {
                    Label("選擇影片", systemImage: "photo.on.rectangle")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .navigationTitle("FrameCap")
        .onChange(of: selectedItem) { _, newItem in
            guard let item = newItem else { return }
            // 立即清空選取，才能重複選取同一支影片
            selectedItem = nil
            startImport(item)
        }
        .alert(
            "無法載入影片",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            ),
            presenting: errorMessage
        ) { _ in
            Button("確定", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private func startImport(_ item: PhotosPickerItem) {
        importTask?.cancel()
        isLoading = true
        errorMessage = nil

        importTask = Task {
            do {
                let video = try await VideoImportService().load(item)
                // 已取消則只刪除複本，不改畫面狀態、不顯示錯誤、不開啟編輯頁
                if Task.isCancelled {
                    TempFiles.remove(video.url)
                    return
                }
                isLoading = false
                importTask = nil
                app.open(video)
            } catch is CancellationError {
                // 取消時已立即切回可選片狀態，不需再異動
            } catch let error as ImportError {
                if Task.isCancelled { return }
                isLoading = false
                importTask = nil
                errorMessage = switch error {
                case .loadFailed:
                    "無法載入影片。若影片在 iCloud，請先在「照片」App 下載到本機，並確認儲存空間足夠"
                case .unusable:
                    "這個檔案沒有可用的影像"
                }
            } catch {
                if Task.isCancelled { return }
                isLoading = false
                importTask = nil
                errorMessage = "無法載入影片。若影片在 iCloud，請先在「照片」App 下載到本機，並確認儲存空間足夠"
            }
        }
    }

    private func cancelImport() {
        importTask?.cancel()
        importTask = nil
        isLoading = false
    }
}
