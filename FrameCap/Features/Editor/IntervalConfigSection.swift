import SwiftUI

@MainActor
struct IntervalConfigSection: View {
    @Binding var config: CaptureConfig
    let fps: Double?

    @State private var countText: String
    @State private var intervalText: String
    @State private var framesText: String
    @FocusState.Binding var isEditing: Bool
    @ScaledMetric private var fieldWidth: CGFloat = 80
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum ModeChoice: Hashable {
        case count, interval
    }

    init(config: Binding<CaptureConfig>, fps: Double?, isEditing: FocusState<Bool>.Binding) {
        _config = config
        self.fps = fps
        _isEditing = isEditing
        switch config.wrappedValue.mode {
        case .count(let n):
            _countText = State(initialValue: "\(n)")
            _intervalText = State(initialValue: "1.0")
            _framesText = State(initialValue: "1")
        case .interval(let seconds):
            _countText = State(initialValue: "10")
            _intervalText = State(initialValue: String(seconds))
            _framesText = State(initialValue: "\(Self.frames(in: seconds, fps: fps))")
        }
    }

    private var selectedMode: ModeChoice {
        switch config.mode {
        case .count: .count
        case .interval: .interval
        }
    }

    private var plannedCount: Int {
        CaptureTimes.count(config.mode, in: config.range)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("取樣模式", selection: Binding(
                get: { selectedMode },
                set: { newMode in
                    switch newMode {
                    case .count:
                        config.mode = .count(parsedCount)
                    case .interval:
                        config.mode = .interval(enteredInterval)
                    }
                }
            )) {
                Text("固定張數").tag(ModeChoice.count)
                Text("固定間隔").tag(ModeChoice.interval)
            }
            .pickerStyle(.segmented)

            switch config.mode {
            case .count(let n):
                rowLayout {
                    Text("張數")
                    Spacer()
                    TextField("張數", text: $countText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: fieldWidth)
                        .focused($isEditing)
                        .onChange(of: countText) { config.mode = .count(parsedCount) }
                    Stepper("張數", value: Binding(
                        get: { n },
                        set: { newValue in
                            let value = n < 1 ? 1 : n > CaptureTimes.maxCount ? CaptureTimes.maxCount : newValue
                            config.mode = .count(value)
                            countText = "\(value)"
                        }
                    ), in: 1...CaptureTimes.maxCount)
                    .labelsHidden()
                }

            case .interval(let seconds):
                rowLayout {
                    if config.usesFrames {
                        TextField("間隔格數", text: $framesText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: fieldWidth)
                            .focused($isEditing)
                            .onChange(of: framesText) { config.mode = .interval(enteredInterval) }
                    } else {
                        TextField("間隔秒數", text: $intervalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: fieldWidth)
                            .focused($isEditing)
                            .onChange(of: intervalText) { config.mode = .interval(enteredInterval) }
                    }
                    if let fps {
                        Picker("間隔單位", selection: Binding(
                            get: { config.usesFrames },
                            set: { switchUnit(toFrames: $0, from: seconds, fps: fps) }
                        )) {
                            Text("秒").tag(false)
                            Text("格").tag(true)
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    } else {
                        Text("秒")
                    }
                    Spacer()
                    if config.usesFrames {
                        Stepper("間隔格數", value: Binding(
                            get: { parsedFrames },
                            set: { framesText = "\(parsedFrames < 1 ? 1 : $0)" }
                        ), in: 1...1_000_000)
                        .labelsHidden()
                    } else {
                        Stepper("間隔秒數", value: Binding(
                            get: { seconds },
                            set: { newValue in
                                let raw = seconds < 0.1 ? 0.1 : min(newValue, 3600)
                                let value = (raw * 1e9).rounded() / 1e9
                                config.mode = .interval(value)
                                intervalText = String(value)
                            }
                        ), in: 0.1...3600, step: 0.1)
                        .labelsHidden()
                    }
                }
            }

            statusText
                .font(.subheadline)
                .foregroundStyle((1...CaptureTimes.maxCount).contains(plannedCount) ? Color.secondary : Color.red)

            if let hintText {
                hintText
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Toggle(isOn: $config.watermark) {
                Text("時間碼浮水印")
                Text("在右下角加上影片時間")
            }
        }
        .toolbar {
            // 數字鍵盤沒有 Return 鍵
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { isEditing = false }
            }
        }
    }

    /// 貼上的全形數字（１２）轉成半形，否則無法解析。
    private func halfwidth(_ text: String) -> String {
        text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
    }

    /// 無法解析時回傳 0，代表設定無效。
    private var parsedCount: Int { Int(halfwidth(countText)) ?? 0 }

    private var parsedInterval: Double {
        let text = halfwidth(intervalText).replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let seconds = Double(text), seconds.isFinite else { return 0 }
        return seconds
    }

    private var parsedFrames: Int { Int(halfwidth(framesText)) ?? 0 }

    private var enteredInterval: Double {
        if config.usesFrames, let fps { return Double(parsedFrames) / fps }
        return parsedInterval
    }

    private static func frames(in seconds: Double, fps: Double?) -> Int {
        Int(min(max(seconds * (fps ?? 0), 1), 1_000_000).rounded())
    }

    private func switchUnit(toFrames: Bool, from seconds: Double, fps: Double) {
        config.usesFrames = toFrames
        if toFrames {
            let frames = Self.frames(in: seconds, fps: fps)
            framesText = "\(frames)"
            config.mode = .interval(Double(frames) / fps)
        } else if seconds > 0 {
            // 只進位顯示的文字，`mode` 保留精確值，切換單位才不會改變張數；進位是因為 0.033 比 1/30 短，會重複
            intervalText = String((seconds * 1000 - 1e-6).rounded(.up) / 1000)
        } else {
            config.mode = .interval(parsedInterval)
        }
    }

    private var estimatedCount: Int {
        CaptureTimes.distinctCount(config.mode, in: config.range, fps: fps)
    }

    private func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    private var hintText: Text? {
        guard let fps, (1...CaptureTimes.maxCount).contains(plannedCount) else { return nil }
        if estimatedCount < plannedCount { return Text("重複的畫格會略過") }
        guard case .interval(let seconds) = config.mode, config.usesFrames else { return nil }
        return Text("以 \(number(fps, digits: 2)) fps 計算，約 \(number(seconds, digits: 3)) 秒")
    }

    private var rowLayout: AnyLayout {
        dynamicTypeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    }

    private var statusText: Text {
        switch (plannedCount, selectedMode) {
        case (0, .count): Text("請輸入 1 到 \(CaptureTimes.maxCount) 的張數")
        case (0, .interval) where config.usesFrames && parsedFrames < 1: Text("間隔至少 1 格")
        case (0, .interval): Text("間隔至少 \(CaptureTimes.minInterval, format: .number) 秒")
        case (1, _): Text("將產生 1 張（起點的畫格）")
        case (...CaptureTimes.maxCount, _) where estimatedCount == plannedCount: Text("將產生 \(plannedCount) 張")
        case (...CaptureTimes.maxCount, _): Text("約 \(estimatedCount) 張")
        case (_, .count): Text("最多 \(CaptureTimes.maxCount) 張，請減少張數")
        case (_, .interval): Text("超過 \(CaptureTimes.maxCount) 張，請拉長間隔或縮短區間")
        }
    }
}
