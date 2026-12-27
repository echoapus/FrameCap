import SwiftUI

@MainActor
struct IntervalConfigSection: View {
    @Binding var config: CaptureConfig

    @State private var countText: String
    @State private var intervalText: String

    private enum ModeChoice: Hashable {
        case count, interval
    }

    init(config: Binding<CaptureConfig>) {
        _config = config
        switch config.wrappedValue.mode {
        case .count(let n):
            _countText = State(initialValue: "\(n)")
            _intervalText = State(initialValue: "1.0")
        case .interval(let seconds):
            _countText = State(initialValue: "10")
            _intervalText = State(initialValue: String(format: "%.1f", seconds))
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
                        config.mode = .count(10)
                        countText = "10"
                    case .interval:
                        config.mode = .interval(1.0)
                        intervalText = "1.0"
                    }
                }
            )) {
                Text("固定張數").tag(ModeChoice.count)
                Text("固定間隔").tag(ModeChoice.interval)
            }
            .pickerStyle(.segmented)

            switch config.mode {
            case .count(let n):
                HStack {
                    Text("張數")
                    Spacer()
                    TextField("張數", text: $countText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .onChange(of: countText) { _, newValue in
                            if let parsed = Int(newValue) {
                                config.mode = .count(parsed)
                            } else {
                                config.mode = .count(0)
                            }
                        }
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
                HStack {
                    Text("間隔（秒）")
                    Spacer()
                    TextField("秒數", text: $intervalText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .onChange(of: intervalText) { _, newValue in
                            let text = newValue.replacingOccurrences(
                                of: Locale.current.decimalSeparator ?? ".",
                                with: "."
                            )
                            if let parsed = Double(text) {
                                config.mode = .interval(parsed)
                            } else {
                                config.mode = .interval(0)
                            }
                        }
                    Stepper("間隔秒數", value: Binding(
                        get: { seconds },
                        set: { newValue in
                            let rounded = (newValue * 10).rounded() / 10
                            let value = seconds < CaptureTimes.minInterval ? CaptureTimes.minInterval : rounded
                            config.mode = .interval(value)
                            intervalText = String(format: "%.1f", value)
                        }
                    ), in: CaptureTimes.minInterval...3600, step: 0.1)
                    .labelsHidden()
                }
            }

            statusText
                .font(.subheadline)
                .foregroundStyle((1...CaptureTimes.maxCount).contains(plannedCount) ? Color.secondary : Color.red)

            Toggle("時間戳浮水印", isOn: $config.watermark)
        }
    }

    private var statusText: Text {
        if plannedCount == 0 {
            Text("請輸入有效數值")
        } else if plannedCount > CaptureTimes.maxCount {
            Text("上限 \(CaptureTimes.maxCount) 張")
        } else {
            Text("將產生 \(plannedCount) 張")
        }
    }
}
