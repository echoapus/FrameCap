import PhotosUI
import SwiftUI

@MainActor
struct VideoPickerScreen: View {
    @Environment(AppModel.self) private var app
    @State private var selectedItem: PhotosPickerItem?
    @State private var isLoading = false
    @State private var importTask: Task<Void, Never>?
    @State private var errorMessage: LocalizedStringKey?

    private var title: Text {
        Text("留下星星最美麗的樣子").bold()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                FrameStackArt()

                if isLoading {
                    ProgressView("正在載入影片…")
                        .controlSize(.large)
                } else {
                    VStack(spacing: 10) {
                        // 窄螢幕先縮小字級；都放不下（例如無障礙大字級）才用大字換行
                        ViewThatFits(in: .horizontal) {
                            title.font(.largeTitle)
                            title.font(.title)
                            title.font(.title2)
                            title.font(.largeTitle)
                        }
                        Text("選一段區間，一次最多 \(CaptureTimes.maxCount) 張\n挑好再存到「照片」")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .bottomAction {
            if isLoading {
                Button(role: .cancel) {
                    cancelImport()
                } label: {
                    Text("取消")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .secondaryButton()
            } else {
                PhotosPicker(
                    selection: $selectedItem,
                    matching: .videos,
                    preferredItemEncoding: .current
                ) {
                    PrimaryLabel(title: "選擇影片")
                }
                .primaryButton()
            }
        }
        .navigationTitle("FrameCap")
        .navigationBarTitleDisplayMode(.inline)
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

/// 與 App 圖示相同的畫格堆疊。
private struct FrameStackArt: View {
    var body: some View {
        ZStack {
            card.foregroundStyle(.white.opacity(0.18)).offset(x: 28, y: -28)
            card.foregroundStyle(.white.opacity(0.42))
            card.foregroundStyle(Color.accentColor.gradient)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.black)
                }
                .shadow(color: .black.opacity(0.4), radius: 12)
                .offset(x: -28, y: 28)
        }
        .padding(28)
        .accessibilityHidden(true)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .frame(width: 150, height: 114)
    }
}
