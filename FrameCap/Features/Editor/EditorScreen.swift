import SwiftUI

@MainActor
struct EditorScreen: View {
    @Environment(AppModel.self) private var app
    @Bindable var session: Session
    @State private var model: EditorModel
    @State private var spaceError = false
    @FocusState private var isEditing: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(session: Session) {
        self.session = session
        _model = State(initialValue: EditorModel(video: session.video))
    }

    private var plannedCount: Int {
        CaptureTimes.count(session.config.mode, in: session.config.range)
    }

    private var canStart: Bool {
        (1...CaptureTimes.maxCount).contains(plannedCount)
    }

    private var aspectRatio: CGFloat {
        let size = session.video.pixelSize
        guard size.width > 0, size.height > 0 else { return 16 / 9 }
        return size.width / size.height
    }

    private var playerMaxHeight: CGFloat {
        if verticalSizeClass == .compact { return 160 }
        return horizontalSizeClass == .regular ? 480 : 340
    }

    private var timeLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                PlayerContainerView(player: model.player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: playerMaxHeight)
                    .background(.black)
                    .overlay {
                        if model.previewFailed {
                            Text("無法預覽影片")
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .bottom) {
                        HStack {
                            playButton
                            Spacer()
                            HStack {
                                Text(Timecode.string(model.playhead))
                                    .accessibilityLabel("目前位置 \(Timecode.string(model.playhead))")
                                if let fps = session.video.fps {
                                    Text(verbatim: "\(fps.formatted(.number.precision(.fractionLength(0...2)))) fps")
                                }
                            }
                            .font(.footnote.monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassSurface(in: Capsule())
                        }
                        .padding(12)
                        // 疊在影片上的控制項限制字級，避免互相遮住
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }

                VStack(spacing: 10) {
                    RangeSlider(
                        range: $session.config.range,
                        bounds: session.video.start...session.video.lastFrame,
                        playhead: model.playhead,
                        onDragStart: { model.beginDrag(at: $0) },
                        onDragChange: { model.dragChanged(to: $0) },
                        onDragEnd: { model.endDrag(at: $0) }
                    )

                    timeLayout {
                        Text("起點 \(Timecode.string(session.config.range.lowerBound))")
                        Spacer(minLength: 0)
                        Text("終點 \(Timecode.string(session.config.range.upperBound))")
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                IntervalConfigSection(config: $session.config, fps: session.video.fps, isEditing: $isEditing)
                    .padding()
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        // 橫向時鍵盤只留下很少空間，輸入時先收起按鈕
        .bottomAction(isVisible: !(isEditing && verticalSizeClass == .compact)) {
            Button {
                startCapture()
            } label: {
                PrimaryLabel(title: "開始截圖")
            }
            .primaryButton()
            .disabled(!canStart)
        }
        .navigationTitle("設定區間")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            model.startObserving()
        }
        .onDisappear {
            model.stopObserving()
        }
        .alert("儲存空間不足", isPresented: $spaceError) {
            Button("確定", role: .cancel) {}
        } message: {
            Text("裝置剩餘空間不足，請釋放空間或減少截圖張數後再試")
        }
    }

    private var canPlay: Bool {
        session.config.range.lowerBound < session.config.range.upperBound
            && (!model.isSeeking || model.isPlaying)
            && !model.isDragging
            && !model.previewFailed
    }

    private var playButton: some View {
        Button {
            model.togglePlay(in: session.config.range)
        } label: {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                .font(.title3)
                .foregroundStyle(.primary)
                .frame(minWidth: 48, minHeight: 48)
                .glassSurface(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .opacity(canPlay ? 1 : 0.4)
        .accessibilityLabel(model.isPlaying ? "暫停" : "播放")
    }

    private func startCapture() {
        model.pause()
        let count = CaptureTimes.distinctCount(session.config.mode, in: session.config.range, fps: session.video.fps)
        guard FrameExtractionService.hasSpace(for: session.video.pixelSize, count: count) else {
            spaceError = true
            return
        }
        app.startCapture()
    }
}
