import SwiftUI

@MainActor
struct IntervalConfigSection: View {
    @Binding var config: CaptureConfig

    @State private var countText: String
    @State private var intervalText: String
    @FocusState.Binding var isEditing: Bool
    @ScaledMetric private var fieldWidth: CGFloat = 80
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum ModeChoice: Hashable {
        case count, interval
    }

    init(config: Binding<CaptureConfig>, isEditing: FocusState<Bool>.Binding) {
        _config = config
        _isEditing = isEditing
        switch config.wrappedValue.mode {
        case .count(let n):
            _countText = State(initialValue: "\(n)")
            _intervalText = State(initialValue: "1.0")
        case .interval(let seconds):
            _countText = State(initialValue: "10")
            _intervalText = State(initialValue: String(seconds))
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
                        config.mode = .interval(parsedInterval)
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
                    Text("間隔（秒）")
                    Spacer()
                    TextField("秒數", text: $intervalText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: fieldWidth)
                        .focused($isEditing)
                        .onChange(of: intervalText) { config.mode = .interval(parsedInterval) }
                    Stepper("間隔秒數", value: Binding(
                        get: { seconds },
                        set: { newValue in
                            let raw = seconds < CaptureTimes.minInterval ? CaptureTimes.minInterval : min(newValue, 3600)
                            let value = (raw * 1e9).rounded() / 1e9
                            config.mode = .interval(value)
                            intervalText = String(value)
                        }
                    ), in: CaptureTimes.minInterval...3600, step: 0.1)
                    .labelsHidden()
                }
            }

            statusText
                .font(.subheadline)
                .foregroundStyle((1...CaptureTimes.maxCount).contains(plannedCount) ? Color.secondary : Color.red)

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

    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    }

    private var statusText: Text {
        switch (plannedCount, selectedMode) {
        case (0, .count): Text("請輸入 1 到 \(CaptureTimes.maxCount) 的張數")
        case (0, .interval): Text("間隔至少 \(CaptureTimes.minInterval, format: .number) 秒")
        case (1, _): Text("將產生 1 張（起點的畫格）")
        case (...CaptureTimes.maxCount, _): Text("將產生 \(plannedCount) 張")
        case (_, .count): Text("最多 \(CaptureTimes.maxCount) 張，請減少張數")
        case (_, .interval): Text("超過 \(CaptureTimes.maxCount) 張，請拉長間隔或縮短區間")
        }
    }
}
