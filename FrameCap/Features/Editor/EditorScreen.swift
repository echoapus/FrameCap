import SwiftUI

@MainActor
struct EditorScreen: View {
    @Environment(AppModel.self) private var app
    @Bindable var session: Session
    @State private var model: EditorModel
    @State private var spaceError = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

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

    private var timeLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                PlayerContainerView(player: model.player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: verticalSizeClass == .compact ? 160 : 340)
                    .background(.black)
                    .overlay {
                        if model.previewFailed {
                            Text("無法預覽影片")
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .bottomLeading) { playButton.padding(12) }
                    .overlay(alignment: .bottomTrailing) {
                        Text(Timecode.string(model.playhead))
                            .font(.footnote.monospacedDigit())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassSurface(in: Capsule())
                            .padding(12)
                            .accessibilityLabel("目前位置 \(Timecode.string(model.playhead))")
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

                IntervalConfigSection(config: $session.config)
                    .padding()
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .bottomAction {
            Button {
                startCapture()
            } label: {
                PrimaryLabel(title: "開始抽取")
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
            Text("裝置剩餘空間不足，請釋放空間或減少抽取張數後再試")
        }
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
        .disabled(
            session.config.range.lowerBound >= session.config.range.upperBound
            || (model.isSeeking && !model.isPlaying)
            || model.isDragging
            || model.previewFailed
        )
        .accessibilityLabel(model.isPlaying ? "暫停" : "播放")
    }

    private func startCapture() {
        model.pause()
        guard FrameExtractionService.hasSpace(for: session.video.pixelSize, count: plannedCount) else {
            spaceError = true
            return
        }
        app.startCapture()
    }
}
