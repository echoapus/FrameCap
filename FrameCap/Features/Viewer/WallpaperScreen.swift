import SwiftUI

/// 畫面上看到的範圍就是存下的桌布，比例與目前螢幕相同。
@MainActor
struct WallpaperScreen: View {
    let frame: CapturedFrame
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var center = CGPoint.zero
    @State private var screen = CGSize.zero
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var saveError: SaveError?
    @GestureState private var drag = CGSize.zero

    init(frame: CapturedFrame) {
        self.frame = frame
    }

    var body: some View {
        ZStack {
            Color.black
                .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
                .overlay {
                    if let image, screen.height > 0 { preview(image) } else { ProgressView() }
                }
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(minWidth: 44, minHeight: 44)
                        .glassSurface(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("關閉")
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()

                Text("拖曳可調整位置")
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassSurface(in: Capsule())
                    .allowsHitTesting(false)

                Button(action: save) {
                    PrimaryLabel(title: isSaving ? "正在儲存…" : isSaved ? "已儲存到「照片」" : "儲存桌布")
                }
                .primaryButton()
                .disabled(image == nil || isSaving || isSaved)
                .frame(maxWidth: 500)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding()
        }
        .task {
            guard image == nil else { return }
            // 用原始尺寸，存下的桌布才不會變糊
            guard let loaded = await ImageLoader().load(frame.url, maxPixel: 16_384) else {
                if !Task.isCancelled { dismiss() }
                return
            }
            center = await Wallpaper.center(of: loaded)
            image = loaded
        }
        .onChange(of: center) { isSaved = false }
        .saveErrorAlert($saveError)
    }

    private func preview(_ image: CGImage) -> some View {
        let area = crop(image, movedBy: drag)
        let scale = screen.width / area.width
        return Image(decorative: image, scale: 1, orientation: .up)
            .resizable()
            .frame(width: Double(image.width) * scale, height: Double(image.height) * scale)
            .offset(x: -area.minX * scale, y: -area.minY * scale)
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { move(image, by: $0.translation) }
            )
            .accessibilityElement()
            .accessibilityLabel("桌布預覽")
            .accessibilityAdjustableAction { direction in
                // 只有超出螢幕的那一邊會移動
                let step = direction == .increment ? -0.1 : 0.1
                move(image, by: CGSize(width: screen.width * step, height: screen.height * step))
            }
    }

    private func crop(_ image: CGImage, movedBy offset: CGSize) -> CGRect {
        let size = CGSize(width: image.width, height: image.height)
        let aspect = screen.width / screen.height
        let start = Wallpaper.crop(size, aspect: aspect, center: center)
        let scale = start.width / screen.width
        return Wallpaper.crop(size, aspect: aspect, center: CGPoint(
            x: start.midX - offset.width * scale, y: start.midY - offset.height * scale))
    }

    private func move(_ image: CGImage, by offset: CGSize) {
        guard !isSaving else { return }
        let moved = crop(image, movedBy: offset)
        center = CGPoint(x: moved.midX, y: moved.midY)
    }

    private func save() {
        guard let image, screen.height > 0, !isSaving else { return }
        let area = crop(image, movedBy: .zero)
        let directory = frame.url.deletingLastPathComponent()
        isSaving = true
        Task {
            defer { isSaving = false }
            do throws(SaveError) {
                try await Wallpaper.save(image, crop: area, in: directory)
                isSaved = true
            } catch {
                saveError = error
            }
        }
    }
}
