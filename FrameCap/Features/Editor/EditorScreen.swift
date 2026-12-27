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

    private var playbackLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                PlayerContainerView(player: model.player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxHeight: verticalSizeClass == .compact ? 160 : 340)
                    .overlay {
                        if model.previewFailed {
                            Text("無法預覽影片")
                                .foregroundStyle(.white)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(spacing: 8) {
                    playbackLayout {
                        Button {
                            model.togglePlay(in: session.config.range)
                        } label: {
                            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .frame(width: 44, height: 44)
                        }
                        .disabled(
                            session.config.range.lowerBound >= session.config.range.upperBound
                            || (model.isSeeking && !model.isPlaying)
                            || model.isDragging
                            || model.previewFailed
                        )
                        .accessibilityLabel(model.isPlaying ? "暫停" : "播放")

                        Spacer()

                        Text("\(Timecode.string(session.config.range.lowerBound)) – \(Timecode.string(session.config.range.upperBound))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    RangeSlider(
                        range: $session.config.range,
                        bounds: session.video.start...session.video.lastFrame,
                        playhead: model.playhead,
                        onDragStart: { model.beginDrag(at: $0) },
                        onDragChange: { model.dragChanged(to: $0) },
                        onDragEnd: { model.endDrag(at: $0) }
                    )
                }

                IntervalConfigSection(config: $session.config)
                    .padding()
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

                Button {
                    startCapture()
                } label: {
                    Text("開始抽取")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canStart)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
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

    private func startCapture() {
        model.pause()
        guard FrameExtractionService.hasSpace(for: session.video.pixelSize, count: plannedCount) else {
            spaceError = true
            return
        }
        app.startCapture()
    }
}
