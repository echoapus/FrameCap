import SwiftUI
import UIKit

@MainActor
struct ResultViewerScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @State private var model: ResultViewerModel
    @State private var gridWidth: CGFloat = 0

    init(result: ExtractionResult) {
        _model = State(initialValue: ResultViewerModel(result: result))
    }

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 2)]

    private var cellMaxPixel: Int {
        let count = max(((gridWidth + 2) / 112).rounded(.down), 1)
        let cellWidth = gridWidth > 0 ? (gridWidth + 2) / count - 2 : 130
        return max(Int((cellWidth * displayScale).rounded()), 1)
    }

    private var activeSaveError: SaveError? {
        if case .failed(let error) = model.exportState { return error }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.result.failedCount > 0 {
                Text("成功 \(model.result.frames.count)、失敗 \(model.result.failedCount)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.4))
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(Array(model.result.frames.enumerated()), id: \.element.id) { index, frame in
                            FrameThumbnailCell(
                                index: index,
                                frame: frame,
                                isSelected: model.selected.contains(frame.id),
                                isSaving: model.isSaving,
                                maxPixel: cellMaxPixel,
                                imageLoader: model.imageLoader,
                                onTap: { if !model.isSaving { model.activeFrameID = frame.id } },
                                onToggleSelect: { model.toggle(frame.id) }
                            )
                        }
                    }
                }
                .onChange(of: model.activeFrameID) { old, new in
                    // 關閉全螢幕後，捲到最後看的那一張
                    if new == nil, let old { proxy.scrollTo(old) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        }
        .navigationTitle("已選 \(model.selectedCount) / \(model.result.frames.count)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("捨棄", role: .destructive) {
                    guard !model.isSaving else { return }
                    model.showDiscardConfirm = true
                }
                .disabled(model.isSaving)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(model.isAllSelected ? "取消全選" : "全選") {
                    model.toggleSelectAll()
                }
                .disabled(model.isSaving)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button {
                    model.save(app: app)
                } label: {
                    if model.isSaving {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在儲存…")
                        }
                    } else {
                        Text("儲存 (\(model.selectedCount))")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selectedCount == 0 || model.isSaving)
                Spacer()
            }
        }
        .confirmationDialog(
            "確定要捨棄這次抽取的畫格嗎？",
            isPresented: $model.showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("捨棄", role: .destructive) {
                guard !model.isSaving else { return }
                app.discardResult()
            }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { model.activeFrameID != nil },
                set: { if !$0 { model.activeFrameID = nil } }
            )
        ) {
            FullScreenPagerView(model: model, initialID: model.activeFrameID)
        }
        .alert(
            saveErrorTitle(activeSaveError),
            isPresented: Binding(
                get: { activeSaveError != nil },
                set: { if !$0 { model.clearSaveError() } }
            ),
            presenting: activeSaveError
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
            Text(saveErrorMessage(error))
        }
    }

    private func saveErrorTitle(_ error: SaveError?) -> String {
        switch error {
        case .denied: "沒有「照片」權限"
        case .restricted: "無法存取「照片」"
        case .failed, .none: "儲存失敗"
        }
    }

    private func saveErrorMessage(_ error: SaveError) -> String {
        switch error {
        case .denied:
            "需要「照片」加入權限才能儲存圖片，請前往「設定」開啟權限。"
        case .restricted:
            "此裝置限制存取「照片」，無法儲存圖片。"
        case .failed:
            "儲存失敗，請確認儲存空間足夠後再試。"
        }
    }
}

@MainActor
private struct FrameThumbnailCell: View {
    let index: Int
    let frame: CapturedFrame
    let isSelected: Bool
    let isSaving: Bool
    let maxPixel: Int
    let imageLoader: ImageLoader
    let onTap: () -> Void
    let onToggleSelect: () -> Void

    @State private var image: CGImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onTap) {
                Color.secondary.opacity(0.15)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let image {
                            Image(decorative: image, scale: 1, orientation: .up)
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .clipped()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottomLeading) {
                Text(Timecode.string(frame.seconds))
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .background(.black.opacity(0.55))
                    .allowsHitTesting(false)
            }

            Button(action: onToggleSelect) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.white)
                    .background(
                        Circle()
                            .fill(isSelected ? Color.white : Color.black.opacity(0.35))
                            .padding(2)
                    )
                    .padding(6)
                    .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .disabled(isSaving)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(index + 1) 張，\(Timecode.string(frame.seconds))")
        .accessibilityValue(isSelected ? "已勾選" : "未勾選")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .accessibilityAction(named: isSelected ? "取消勾選" : "勾選") { onToggleSelect() }
        .task(id: maxPixel) {
            let loaded = await imageLoader.load(frame.url, maxPixel: maxPixel)
            if !Task.isCancelled {
                image = loaded
            }
        }
        .onDisappear {
            image = nil
        }
    }
}

@MainActor
private struct FullScreenPagerView: View {
    let model: ResultViewerModel
    @Environment(\.displayScale) private var displayScale
    @State private var currentID: CapturedFrame.ID?
    @State private var longEdge: CGFloat = 0
    @State private var scrolling = false

    init(model: ResultViewerModel, initialID: CapturedFrame.ID?) {
        self.model = model
        _currentID = State(initialValue: initialID)
    }

    private var currentIndex: Int? {
        guard let currentID else { return nil }
        return model.result.frames.firstIndex { $0.id == currentID }
    }

    private var maxPixel: Int {
        guard longEdge > 0 else { return 0 }
        return max(Int((longEdge * displayScale).rounded()), 1)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(model.result.frames.enumerated()), id: \.element.id) { index, frame in
                        let shouldLoad = currentIndex.map { abs($0 - index) <= 1 } ?? false
                        FullScreenPageCell(
                            frame: frame,
                            shouldLoad: shouldLoad,
                            maxPixel: maxPixel,
                            imageLoader: model.imageLoader
                        )
                        .containerRelativeFrame(.horizontal)
                        .accessibilityElement()
                        .accessibilityLabel("第 \(index + 1) 張，\(Timecode.string(frame.seconds))")
                        .accessibilityAddTraits(.isImage)
                        .id(frame.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentID)
            .onScrollPhaseChange { _, phase in
                scrolling = phase != .idle
            }
            .onChange(of: currentID) { _, id in
                if let id, model.activeFrameID != nil { model.activeFrameID = id }
            }
            .ignoresSafeArea()

            HStack {
                Button {
                    model.activeFrameID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white, .black.opacity(0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("關閉")

                Spacer()

                if let currentIndex {
                    Text("\(currentIndex + 1) / \(model.result.frames.count)\n\(Timecode.string(model.result.frames[currentIndex].seconds))")
                        .multilineTextAlignment(.center)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                }

                Spacer()

                if let currentID {
                    let isSelected = model.selected.contains(currentID)
                    Button {
                        model.toggle(currentID)
                    } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(.white, isSelected ? Color.accentColor : Color.white)
                            .padding(6)
                            .background(.black.opacity(0.6), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(model.isSaving || scrolling)
                    .accessibilityLabel(isSelected ? "取消勾選" : "勾選")
                }
            }
            .padding()
        }
        .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { longEdge = $0 }
    }
}

@MainActor
private struct FullScreenPageCell: View {
    let frame: CapturedFrame
    let shouldLoad: Bool
    let maxPixel: Int
    let imageLoader: ImageLoader

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: shouldLoad ? maxPixel : 0) {
            guard shouldLoad, maxPixel > 0 else {
                image = nil
                return
            }
            let loaded = await imageLoader.load(frame.url, maxPixel: maxPixel)
            if !Task.isCancelled {
                image = loaded
            }
        }
        .onDisappear {
            image = nil
        }
    }
}
