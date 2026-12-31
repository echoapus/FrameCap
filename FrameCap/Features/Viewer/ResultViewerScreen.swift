import SwiftUI
import UIKit

@MainActor
struct ResultViewerScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @State private var model: ResultViewerModel
    @State private var gridWidth: CGFloat = 0

    init(model: ResultViewerModel) {
        _model = State(initialValue: model)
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
            if model.result.failedCount > 0 || model.result.skippedCount > 0 {
                VStack {
                    if model.result.failedCount > 0 {
                        Text("成功 \(model.result.frames.count)、失敗 \(model.result.failedCount)")
                    }
                    if model.result.skippedCount > 0 {
                        Text("共 \(model.result.frames.count) 張，已略過重複畫格")
                    }
                }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.4))
            }

            recommendationBar

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(Array(model.visibleFrames.enumerated()), id: \.element.id) { index, frame in
                            FrameThumbnailCell(
                                index: index,
                                frame: frame,
                                isSelected: model.selected.contains(frame.id),
                                isRecommended: model.isRecommended(frame.id),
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
        .task(priority: .utility) { await model.findRecommended() }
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
                // iPad 的確認框是指向按鈕的浮動視窗，要掛在按鈕上
                .confirmationDialog(
                    "確定要捨棄這次擷取的畫格嗎？",
                    isPresented: $model.showDiscardConfirm,
                    titleVisibility: .visible
                ) {
                    Button("捨棄", role: .destructive) {
                        guard !model.isSaving else { return }
                        model.refineTask?.cancel()
                        app.discardResult()
                    }
                    Button("取消", role: .cancel) {}
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(model.isAllSelected ? "取消全選" : "全選") {
                    model.toggleSelectAll()
                }
                .disabled(model.isSaving)
            }
        }
        .bottomAction {
            Button {
                model.save(app: app)
            } label: {
                PrimaryLabel(title: model.isSaving ? "正在儲存…"
                             : model.selectedCount == 0 ? "選取要儲存的畫格" : "儲存 \(model.selectedCount) 張")
            }
            .primaryButton()
            .disabled(model.selectedCount == 0 || model.isSaving || model.refineProgress != nil)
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

    private var recommendationBar: some View {
        HStack {
            if let recommended = model.recommended {
                if recommended.isEmpty {
                    Text("沒有找到可推薦的畫格")
                } else {
                    Toggle(isOn: $model.showsRecommendedOnly) {
                        Label("只看推薦（\(recommended.count) 張）", systemImage: "star.fill")
                    }
                    .foregroundStyle(.primary)
                    .disabled(model.isSaving)
                }
            } else {
                ProgressView()
                Text("正在找推薦的畫格…")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func saveErrorTitle(_ error: SaveError?) -> LocalizedStringKey {
        switch error {
        case .denied: "沒有「照片」權限"
        case .restricted: "無法存取「照片」"
        case .failed, .none: "儲存失敗"
        }
    }

    private func saveErrorMessage(_ error: SaveError) -> LocalizedStringKey {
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
    let isRecommended: Bool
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
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 3).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if isRecommended {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .padding(5)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(Timecode.string(frame.seconds))
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(6)
                    .allowsHitTesting(false)
            }

            Button(action: onToggleSelect) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? .black : .white, Color.accentColor)
                    .background(Circle().fill(.black.opacity(0.55)))
                    .padding(6)
                    .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecommended ? "第 \(index + 1) 張，\(Timecode.string(frame.seconds))，推薦"
                            : "第 \(index + 1) 張，\(Timecode.string(frame.seconds))")
        .accessibilityValue(isSelected ? "已勾選" : "未勾選")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .accessibilityAction(named: isSelected ? "取消勾選" : "勾選") { onToggleSelect() }
        .disabled(isSaving)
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
struct FullScreenPagerView: View {
    @Bindable var model: ResultViewerModel
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale
    @State private var currentID: CapturedFrame.ID?
    @State private var longEdge: CGFloat = 0
    @State private var scrolling = false
    @State private var showsControls = true

    init(model: ResultViewerModel, initialID: CapturedFrame.ID?) {
        self.model = model
        _currentID = State(initialValue: initialID)
    }

    private var currentIndex: Int? {
        guard let currentID else { return nil }
        return model.visibleFrames.firstIndex { $0.id == currentID }
    }

    private var maxPixel: Int {
        guard longEdge > 0 else { return 0 }
        return max(Int((longEdge * displayScale).rounded()), 1)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(model.visibleFrames.enumerated()), id: \.element.id) { index, frame in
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
            // 點畫面可收起控制項，才看得到被按鈕蓋住的浮水印
            .onTapGesture { withAnimation { showsControls.toggle() } }
            .onChange(of: currentID) { _, id in
                if let id, model.activeFrameID != nil { model.activeFrameID = id }
            }
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        model.activeFrameID = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .frame(minWidth: 44, minHeight: 44)
                            .glassSurface(in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("關閉")

                    Spacer()

                    if let currentIndex {
                        pill("\(currentIndex + 1) / \(model.visibleFrames.count)")
                    }
                }

                Spacer()

                // 勾選放在底部，單手瀏覽時按得到
                if let currentIndex {
                    let frame = model.visibleFrames[currentIndex]
                    refineButton(frame)
                    HStack {
                        pill(Timecode.string(frame.seconds))
                        Spacer()
                        selectButton(frame.id)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding()
            .opacity(showsControls ? 1 : 0)
            .allowsHitTesting(showsControls)
        }
        .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { longEdge = $0 }
        .alert("無法細抽，請確認儲存空間足夠後再試", isPresented: $model.refineFailed) {
            Button("確定", role: .cancel) {}
        }
    }

    private func refineButton(_ frame: CapturedFrame) -> some View {
        let isRefined = model.refinedIDs.contains(frame.id)
        return Button {
            if let session = app.session {
                model.refine(around: frame, video: session.video, watermark: session.config.watermark)
            }
        } label: {
            Group {
                if let progress = model.refineProgress {
                    Text("正在細抽… \(progress.formatted(.percent.precision(.fractionLength(0))))")
                } else if isRefined {
                    Label("附近畫格都已加入", systemImage: "checkmark")
                } else {
                    Label("細抽前後 0.5 秒", systemImage: "plus.magnifyingglass")
                }
            }
            .font(.subheadline.monospacedDigit())
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .glassSurface(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.isSaving || scrolling || isRefined || model.refineProgress != nil)
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.monospacedDigit())
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glassSurface(in: Capsule())
    }

    private func selectButton(_ id: CapturedFrame.ID) -> some View {
        let isSelected = model.selected.contains(id)
        return Button {
            model.toggle(id)
        } label: {
            let label = Label(isSelected ? "已選取" : "選取", systemImage: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.headline)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .contentShape(Capsule())
            if isSelected {
                label.foregroundStyle(.black).background(Color.accentColor, in: Capsule())
            } else {
                label.foregroundStyle(.primary).glassSurface(in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isSaving || scrolling)
        .accessibilityLabel(isSelected ? "取消勾選" : "勾選")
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
