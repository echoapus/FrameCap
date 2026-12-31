# FrameCap LLD（低階設計）

對應 `HLD.md`。程式碼是介面與關鍵邏輯，尚未編譯；標示「待驗證」者須在實機技術驗證時確認。

## 1. 專案設定

- Xcode 26 以上（`@concurrent` 需要 Swift 6.2）、Swift 6 語言模式；Default Actor Isolation = `nonisolated`，UI 型別明確標 `@MainActor`。
- Info.plist：`NSPhotoLibraryAddUsageDescription`。
- `PrivacyInfo.xcprivacy`：`NSPrivacyAccessedAPICategoryDiskSpace`，理由 `E174.1`。
- 錯誤一律用 `log(_:_:)` 記錄。代碼公開才能從裝置紀錄分辨原因；細節可能含檔案路徑，設為私密：

```swift
func log(_ stage: String, _ error: any Error) {
    let e = error as NSError
    Logger().error("\(stage, privacy: .public) \(e.domain, privacy: .public) \(e.code, privacy: .public) \(String(describing: error), privacy: .private)")
}
```

```
FrameCap/                      App target
├── App/        FrameCapApp（含 RootView）、AppModel
├── Features/
│   ├── Picker/     VideoPickerScreen、Movie
│   ├── Editor/     EditorScreen、EditorModel、PlayerContainerView（包 AVPlayerLayer）、RangeSlider、IntervalConfigSection
│   ├── Capturing/  CapturingScreen
│   └── Viewer/     ResultViewerScreen、ResultViewerModel、WallpaperScreen、SaveErrorAlert
├── Services/   VideoImportService、FrameExtractionService、CaptureTimes、WatermarkRenderer（含 Timecode）、PhotoLibraryStore、ImageLoader、TempFiles
└── Models/     CaptureMode、CaptureConfig、SourceVideo、CapturedFrame、ExportState
FrameCapTests/                 測試 target，與 FrameCap/ 同層，不可加入 App target
```

## 2. Models

```swift
struct SourceVideo: Sendable {
    let url: URL
    let start: Double        // 影像軌起點（秒）
    let lastFrame: Double    // 可請求的最後時間點（秒）：影像軌終點前 1 毫秒
    let pixelSize: CGSize    // 已套用 preferredTransform，寬高皆為正
    var fps: Double?         // 平均幀率；讀不到時為 nil
}

enum CaptureMode: Equatable, Sendable { case count(Int), interval(Double) }

struct CaptureConfig: Sendable {
    var range: ClosedRange<Double>          // 初值：整段 start...lastFrame
    var mode: CaptureMode = .count(10)      // 切到間隔模式時初值 1 秒
    var watermark = false
    var usesFrames = false                  // 間隔以「格」輸入
}

struct CapturedFrame: Identifiable, Sendable {
    let id: UUID             // 勾選用 id，不用陣列位置
    let url: URL
    let seconds: Double      // actualTime
}

struct ExtractionResult: Sendable {
    let directory: URL
    let frames: [CapturedFrame]
    let failedCount: Int
    var skippedCount = 0         // 與前一張是同一格而略過
}

enum ExportState: Equatable { case idle, saving, failed(SaveError) }
```

## 3. 時間點計算 `CaptureTimes`

```swift
enum CaptureTimes {
    static let maxCount = 500
    static let minInterval = 0.001

    /// 0 代表設定無效；大於 `maxCount` 代表超過上限（間隔模式最多回傳 `maxCount + 1`）。
    static func count(_ mode: CaptureMode, in range: ClosedRange<Double>) -> Int {
        let length = range.upperBound - range.lowerBound
        guard length.isFinite else { return 0 }
        switch mode {
        case .count(let n):
            guard n >= 1 else { return 0 }
            return length == 0 && n <= maxCount ? 1 : n
        case .interval(let seconds):
            guard seconds.isFinite, seconds >= minInterval else { return 0 }
            // 1e-9：避免 0.3 / 0.1 因浮點誤差少一張，又不會把未滿的間隔算進去。
            let steps = (length / seconds + 1e-9).rounded(.down)
            // 先夾限再轉 Int：損毀影片的極大片長會讓 Int(_:) 當掉。
            return Int(min(steps, Double(maxCount))) + 1
        }
    }

    /// 設定無效或超過上限時回傳空陣列。
    static func times(_ mode: CaptureMode, in range: ClosedRange<Double>) -> [Double] {
        let n = count(mode, in: range)
        guard (1...maxCount).contains(n) else { return [] }
        switch mode {
        case .count:
            guard n > 1 else { return [range.lowerBound] }
            let step = (range.upperBound - range.lowerBound) / Double(n - 1)
            // 最後一張直接用終點：49 * (1 / 49) 這類運算會略小於 1。
            return (0..<n - 1).map { range.lowerBound + Double($0) * step } + [range.upperBound]
        case .interval(let seconds):
            return (0..<n).map { min(range.lowerBound + Double($0) * seconds, range.upperBound) }
        }
    }
}
```

區間限制在匯入時就決定：slider 的範圍是 `video.start...video.lastFrame`，因此 `range` 不會超出最後一格。開始按鈕只在 `1...500` 時啟用。

## 4. 匯入 `VideoImportService`

```swift
struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = try TempFiles.newImportURL(ext: received.file.pathExtension)
            do { try FileManager.default.copyItem(at: received.file, to: copy) }  // closure 返回後原檔失效
            catch { TempFiles.remove(copy); throw error }
            return Movie(url: copy)
        }
    }
}

enum ImportError: Error { case loadFailed, unusable }

struct VideoImportService {
    func load(_ item: PhotosPickerItem) async throws -> SourceVideo
}
```

`load` 步驟：

1. `try Task.checkCancellation()`。不清整個 `tmp/import`：晚到的舊任務會刪掉新影片。
2. `try await item.loadTransferable(type: Movie.self)`；拋錯或 `nil` → 記錄原始錯誤後拋 `.loadFailed`。
3. `AVURLAsset(url:)` → `loadTracks(withMediaType: .video).first`，沒有或拋錯 → 記錄原始錯誤後拋 `.unusable`。
4. 載入 `.timeRange, .nominalFrameRate, .naturalSize, .preferredTransform`。
5. `pixelSize = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform).size`。用 `CGRect` 才會得到正的寬高；`CGSize.applying` 會讓直式影片出現負值。
6. `start`、`end` 須有限且 `end > start`，寬高須有限且大於 0，否則 `.unusable`。
7. `fps = frameRate(nominalFrameRate)`：無效時為 nil，並把 Float 的 23.976 類數值還原成精確的 n × 1000/1001（平均值，用於換算、提示與空間估算）；`lastFrame = max(start, end − 0.001)`。
8. 取得複本之後任何失敗或 `Task.isCancelled`，只刪除自己的複本再拋出。

Picker：

- `PhotosPicker(selection:matching: .videos, preferredItemEncoding: .current)`。
- 選取後立即把 selection 設回 `nil`，才能重選同一支影片。
- 按取消：取消 Task、立即回到可選片狀態。系統下載不保證停止。
- Task 收到成功或錯誤後，在 MainActor 先檢查 `Task.isCancelled`：已取消則刪除複本，不改載入狀態、不顯示錯誤、不呼叫 `app.open`。

| 錯誤 | 提示 |
|---|---|
| `.loadFailed` | 無法載入影片。若影片在 iCloud，請先在「照片」App 下載到本機，並確認儲存空間足夠 |
| `.unusable` | 這個檔案沒有可用的影像 |

## 5. 暫存檔 `TempFiles`

```
tmp/import/<uuid>.<ext>          來源影片
tmp/session/<runID>/<uuid>.jpg   單次抽取
```

```swift
enum TempFiles {
    static func newImportURL(ext: String) throws -> URL   // 需要時建立資料夾；ext 為空時用 mov
    static func newRunDirectory(in parent: URL? = nil) throws -> URL
    static func remove(_ url: URL)                        // 失敗只記 log
    static func removeAll()                               // 清空 tmp 與 Library/Caches；App 啟動與結束時呼叫；停在結果頁時結束不清，避免中斷存圖
}
```

## 6. 導航與 Session `AppModel`

```swift
enum Route: Hashable { case editor, capturing, result }

@MainActor @Observable final class Session {
    let video: SourceVideo
    var config: CaptureConfig        // Editor 直接編輯
    var result: ExtractionResult?

    init(_ video: SourceVideo) {
        self.video = video
        config = CaptureConfig(range: video.start...video.lastFrame)
    }
}

@MainActor @Observable final class AppModel {
    private(set) var session: Session?
    private(set) var done = 0
    private(set) var total = 0
    var notice: LocalizedStringResource?  // 抽取失敗、已儲存 n 張
    private var captureTask: Task<Void, Never>?
    private(set) var cleanup: Task<Void, Never>?   // 測試用來等刪除完成
    var path: [Route] = [] { didSet { leave(oldValue) } }

    func open(_ video: SourceVideo) {
        session = Session(video)
        path = [.editor]
    }

    func startCapture() {
        guard path == [.editor], let session else { return }   // 擋連點
        let video = session.video, config = session.config     // 凍結設定
        done = 0
        total = CaptureTimes.count(config.mode, in: config.range)
        path = [.editor, .capturing]
        let previous = captureTask
        captureTask = Task {
            await previous?.value                  // 等舊任務放掉手上那一張，記憶體才不會疊加
            if Task.isCancelled { return }
            do {
                // scoring：同時進行的推薦評分，見「推薦畫格」；失敗或取消時一併取消
                let r = try await FrameExtractionService().extract(
                    video, config, onFrame: { feed.yield($0) }) { done in
                    if !Task.isCancelled { self.done = done }
                }
                if Task.isCancelled { discard([r.directory]); return }
                session.result = r
                path = [.editor, .result]
            } catch {
                if Task.isCancelled { return }
                path = [.editor]
                notice = message(for: error)
            }
        }
    }

    // 分開並檢查目前畫面：完成瞬間晚到的「取消」不可刪掉剛完成的結果
    func cancelCapture() { if path.last == .capturing { path = [.editor] } }
    func discardResult() { if path.last == .result { path = [.editor] } }

    /// NavigationStack 的 path binding 只透過這裡寫入（系統返回鍵與手勢）。
    func systemNavigated(to new: [Route]) { if path.last != .result { path = new } }

    func close(savedCount: Int) {
        guard path.last == .result else { return }   // 存檔完成時使用者可能已離開
        path = [.editor]
        notice = "已將 \(savedCount) 張儲存到「照片」"
    }

    private func leave(_ old: [Route]) {
        UIApplication.shared.isIdleTimerDisabled = path.last == .capturing   // 抽取時不自動鎖屏
        guard let session else { return }
        if old.last == .capturing, path.last != .capturing { captureTask?.cancel() }
        var unused: [URL] = []
        if old.last == .result, path.last != .result, let r = session.result { unused.append(r.directory) }
        if !old.isEmpty, path.isEmpty { unused.append(session.video.url) }
        discard(unused)
    }

    private func discard(_ urls: [URL]) {          // 可能有 500 個檔案，不擋返回動畫
        guard !urls.isEmpty else { return }
        cleanup = Task.detached { urls.forEach(TempFiles.remove) }
    }
}
```

- 離開畫面的唯一判斷點是 `leave`，按鈕、返回鍵、手勢都經過它。它會刪檔，因此有自己的測試（§11）。
- `NavigationStack(path: Binding(get: { app.path }, set: app.systemNavigated))`。在 Result 上的系統返回一律拒絕，檔案不會被刪；待驗證：拒絕後畫面是否停在 Result。
- `notice` 的 `.alert` 掛在 `NavigationStack` 外層；掛在 Picker 上時，停在 Editor 會看不到提示。
- 自動鎖屏由 `leave` 控制，不用 `onAppear`／`onDisappear`：取消後立即重抽時，舊畫面較晚的 `onDisappear` 會把設定改回去。
- `await` 之後檢查 `Task.isCancelled` 與改 `path` 都在 MainActor，中間不會插入取消。
- 正常完成時 `leave` 也會取消已結束的 Task，沒有作用。
- 每次導航只指定一次完整的 `path`，不可拆成 `removeLast()` 加 `append()`，否則會誤觸清理。
- `session` 與 `result` 離開後不設 `nil`，避免返回動畫中畫面變空白；下次 `open` 會取代。

## 6.1 外觀

- 固定深色（Info.plist `UIUserInterfaceStyle`），強調色為黃色（`AccentColor`）；黃底一律配黑字。圖示在 `Assets.xcassets/AppIcon`，含深色與單色版本。
- `App/Style.swift` 集中外觀差異：iOS 26 用 `glassEffect`／`.glassProminent`，iOS 18 用 `.ultraThinMaterial`／`.borderedProminent`。
- 疊在影片或畫格上的控制項字級上限為 `xxxLarge`。全螢幕點一下可收起或顯示控制項。
- 每個畫面的主要操作用 `bottomAction` 固定在底部。
- CI 用現場產生的 4K 影片擷取 500 張，並截取每個畫面（artifact `screenshots`）。

## 7. Editor

`EditorModel`（`@MainActor @Observable`）：`player`、`playhead`、`isPlaying`、`isDragging`。

- 區間存在 `session.config.range`；播放只更新 `playhead`，不改區間。
- 拖把手：暫停播放，並以 `toleranceBefore/After: .zero` seek 到該把手位置，預覽才會與抽出的畫格一致。seek 進行中只記下最新目標，完成後若目標已變再送一次。
- 首次進入時以不帶回呼的 seek 移到影片起點（影像軌可能晚於音訊開始）。
- 按播放：播放器實際位置（`currentTime()`）不在區間內或已到終點時，從起點開始。以 `playerItem.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 90_000)` 限制終點；收到 `AVPlayerItem.didPlayToEndTimeNotification`（`object: playerItem`）時設 `isPlaying = false`。另監聽 `AVPlayer.rateDidChangeNotification`（例如拔除耳機）與 `failedToPlayToEndTimeNotification`，讓 `isPlaying` 與播放器一致。起訖點重合時停用播放。
- KVO 監聽 `playerItem.status`；`.failed` 時預覽區顯示「無法預覽影片」並停用播放，仍可抽取。
- periodic time observer：間隔 1/30 秒、`queue: .main`、`[weak self]`，closure 內用 `MainActor.assumeIsolated` 更新 `playhead`；只在播放中且沒有拖曳或 seek 時更新，避免播放頭跳回舊位置。
- time observer 與播放結束通知（同樣 `queue: .main`）在 `onAppear` 尚未註冊時才加入，`onDisappear` 暫停並移除。
- 按開始：先暫停播放器 → 以 `CaptureTimes.distinctCount` 估算張數，空間不足則在 Editor 提示並停止 → `app.startCapture()`。
- 兩個把手可重合（抽 1 張），不可交錯。每個把手有 VoiceOver 標籤，並支援 `accessibilityAdjustableAction`，每次 0.1 秒，另有前進／後退 10 秒的動作。觸控範圍往外側加寬到 44 pt。
- 讀得到幀率時，時間碼旁顯示平均幀率（最多兩位小數），間隔可切換「秒／格」：`config.usesFrames` 記住單位，`mode` 一律存秒數（格數 ÷ 平均幀率）。可變幀率影片的「每 N 格」是近似值。單位用分段按鈕，放在數字列上方。提示列只在兩種情況出現：以「格」輸入時顯示幀率與換算；取樣比畫格還密時說明重複會略過，不阻擋。
- 張數顯示「將產生 X 張」；預計有重複時改為「約 X 張」（以平均幀率估算的區間格數）。擷取中只顯示百分比，因為取樣次數不等於最後張數；無效或超過 500 時說明允許範圍與調整方式。切換模式保留各自上次輸入的數值；數字鍵盤上方有「完成」。

## 8. 抽取 `FrameExtractionService`

```swift
enum ExtractionError: Error { case invalidConfig, writeFailed, interrupted, allFailed }

struct FrameExtractionService {
    /// Editor 在開始前呼叫。讀不到容量時放行，由寫檔失敗處理。
    static func hasSpace(for size: CGSize, count: Int) -> Bool

    @concurrent                      // 不論專案的並行預設為何，都離開主執行緒
    func extract(_ video: SourceVideo, _ config: CaptureConfig, in parent: URL? = nil,
                 onFrame: @Sendable (CapturedFrame) -> Void = { _ in },
                 onProgress: @MainActor @Sendable (Int) -> Void) async throws -> ExtractionResult {
        let times = CaptureTimes.times(config.mode, in: config.range)
        guard !times.isEmpty else { throw ExtractionError.invalidConfig }

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video.url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        generator.dynamicRangePolicy = .forceSDR

        let dir: URL
        do { dir = try TempFiles.newRunDirectory(in: parent) }
        catch { log("run directory", error); throw ExtractionError.writeFailed }
        do {
            var frames: [CapturedFrame] = []
            var failed = 0
            var skipped = 0
            var last: CMTime?
            for (i, t) in times.enumerated() {
                try Task.checkCancellation()
                do {
                    // 多加一個刻度：換算誤差落在畫格邊界前會取到前一格
                    let (image, actual) = try await generator.image(
                        at: CMTime(seconds: t + 1 / 90_000, preferredTimescale: 90_000))
                    try Task.checkCancellation()
                    if actual == last {
                        skipped += 1
                    } else {
                        let url = dir.appending(path: "\(UUID().uuidString).jpg")
                        try autoreleasepool {
                            try write(config.watermark
                                      ? WatermarkRenderer().draw(actual.seconds, on: image) : image, to: url)
                        }
                        frames.append(CapturedFrame(id: UUID(), url: url, seconds: actual.seconds))
                        last = actual
                    }
                } catch let error as AVError
                    where [.operationInterrupted, .mediaServicesWereReset].contains(error.code) {
                    log("decode", error)
                    throw ExtractionError.interrupted
                } catch where error is CancellationError || error is ExtractionError {
                    throw error
                } catch {
                    log("decode", error)
                    failed += 1            // 單張解碼失敗
                }
                await onProgress(i + 1)
            }
            guard !frames.isEmpty else { throw ExtractionError.allFailed }
            return ExtractionResult(directory: dir, frames: frames, failedCount: failed, skippedCount: skipped)
        } catch {
            TempFiles.remove(dir)          // 到這裡已沒有人在寫檔
            throw error
        }
    }
}
```

- `draw` 與 `write` 只拋 `ExtractionError.writeFailed`；其他型別會被誤算成單張解碼失敗。
- `generator` 不是 `Sendable`，因此只當區域變數使用，不存成屬性、不傳給其他方法。服務用 `struct` 而不是 `actor`：不跨隔離區，而且 actor 在 `await` 時可重入，本來就不能保證一次一張。待驗證：可通過 Swift 6 檢查。
- `write`：`CGImageDestination`，`UTType.jpeg`，品質 0.9。建立 destination 失敗或 `CGImageDestinationFinalize` 回傳 `false` 都拋 `.writeFailed`。未開浮水印時直接編碼，不重繪。
- `hasSpace`：需要 `寬 × 高 × 0.5 byte × 張數 × 2 + 200 MB`，與 `volumeAvailableCapacityForImportantUsage` 比較。乘 2 是因為圖庫會再複製一份。0.5 是初估值，以 10 張實測校正；檢查通過不保證足夠。

Capturing 畫面只顯示 `app.done / app.total` 與取消按鈕（`app.cancelCapture()`），隱藏返回鍵。

| 錯誤 | 提示（`message(for:)`） |
|---|---|
| `.writeFailed` | 無法寫入圖片，請確認儲存空間足夠後再試 |
| `.interrupted` | 抽取中斷，請再試一次 |
| `.allFailed` | 這個區間無法取得任何畫格 |
| 其他 | 抽取失敗，請再試一次 |

## 9. 浮水印

```swift
struct WatermarkRenderer { func draw(_ seconds: Double, on image: CGImage) throws -> CGImage }

enum Timecode {
    static func string(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "00:00:00.000" }
        let ms = Int((min(s, 359_999.999) * 1000).rounded())   // 先轉整數，避免 59.9996 → 59.1000；上限 99:59:59.999
        return String(format: "%02d:%02d:%02d.%03d",
                      ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}
```

以 `UIImage(cgImage:).draw(in:)` 畫底圖；直接用 `cgContext.draw` 會上下顛倒。格式用 `UIGraphicsImageRendererFormat()`，不用依賴螢幕的 `.default()`。取不到 `cgImage` 時拋 `ExtractionError.writeFailed`。待驗證：在背景繪製文字可通過 Swift 6 檢查。

`UIGraphicsImageRenderer`：尺寸為影像像素，`scale = 1`、`opaque = true`、`preferredRange = .standard`。
位置在旋轉後影像的右下角。以短邊 `S` 為基準：字級 `0.035S`（等寬數字）、內距 `0.012S`、邊距 `0.02S`、圓角 `0.008S`；底色黑 55%，文字白。

## 10. Result 與儲存

```swift
enum SaveError: Error, Equatable { case denied, restricted, failed }

struct PhotoLibraryStore {
    func save(_ urls: [URL]) async throws(SaveError) {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        switch status {
        case .authorized, .limited: break
        case .restricted: throw SaveError.restricted
        default: throw SaveError.denied
        }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in   // 在任意佇列執行，不可繼承 MainActor
                for url in urls {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                }
            }
        } catch {
            log("save", error)               // 需分辨磁碟滿與圖庫限制
            throw SaveError.failed
        }
    }
}
```

- 勾選：`Set<CapturedFrame.ID>`，預設不選。點縮圖開全螢幕，點角落圓圈切換勾選；全螢幕也可切換。提供「全選／取消全選」，只作用於目前顯示的畫格。
- 傳入 `save` 的 URL 由 `result.frames.filter { selected.contains($0.id) }` 取得，維持時間順序。
- 按儲存時同步設為 `.saving`；0 張或 `.saving` 時停用儲存按鈕，`.saving` 時停用「捨棄」與勾選。任何失敗都改為 `.failed(error)`，恢復操作。
- 一律隱藏系統返回鍵；工具列「捨棄」以 `confirmationDialog` 確認後呼叫 `app.discardResult()`。
- 成功 → `app.close(savedCount:)`，由 RootView 顯示「已將 n 張儲存到「照片」」；回到 Editor，影片保留。
- `.denied` → 提示並提供前往設定；`.restricted` → 只說明裝置限制；`.failed` → 保留檔案，可重試。
- `failedCount > 0` 時頂部顯示「成功 X、失敗 Y」；`skippedCount > 0` 時顯示「共 X 張，已略過重複畫格」。

### 推薦畫格 `BestFrames`

- 抽格時每存好一張就透過 `AsyncStream` 排入評分（從檔案讀，長邊降採樣到 1920 px），同時最多 2 張；抽格不等評分，沒評完的進結果頁後繼續，不擋瀏覽與儲存。全部評完才挑選。取消擷取或離開結果頁即停止。全在裝置上進行。
- 分數為 Vision `VNDetectFaceCaptureQualityRequest` 中主角臉部的拍攝品質；沒有臉則不列入。主角是最清楚的臉（高度至少為最大臉的 1/3），不是最大的，避免選到前景模糊的人。臉寬至少 80 px 時再以 `VNDetectFaceLandmarksRequest` 量眼睛高寬比，兩眼都低於 0.12 視為閉眼，不列入。
- 挑選：取分數中位數以上，由高到低，彼此至少相隔 0.5 秒，最多為張數的 1/5（至少 5 張）。
- 推薦的畫格顯示星號，可切換「只看推薦」；不刪除、不自動勾選。
- 限制：假設只有一位主角；0.12 與 0.5 秒是初始值，待實機直拍校正。

### 細抽附近畫格

- 全螢幕按「細抽前後 0.5 秒」：以 `CaptureTimes.nearby` 取範圍（可超出原本選的區間，不超出影片），`.interval(1 / fps)` 逐格抽取；讀不到幀率時以 30 fps 計算。
- 新畫格依時間插入結果，以時間去除重複，並解除「只看推薦」；不重新推薦。每一格只能細抽一次。
- 檔案放在 `result.directory` 的子資料夾，捨棄時一起刪除。細抽中停用儲存；捨棄會取消細抽。

### 裁成桌布 `Wallpaper`

- 全螢幕按「裁成桌布」開啟預覽：以原始尺寸載入，比例與目前視窗相同，取最大範圍並以主角的臉為中心（沒有臉則置中），可拖曳調整。看到的範圍就是存下的範圍，不縮放。
- 儲存時裁切並寫成 JPEG，經 `PhotoLibraryStore` 存入後刪除暫存檔；錯誤提示與結果頁共用 `saveErrorAlert`。

縮圖與全螢幕圖共用一個 `actor ImageLoader`，以 `CGImageSourceCreateThumbnailAtIndex` 降採樣（`FromImageAlways`、`ShouldCacheImmediately`、`MaxPixelSize`）。由 `ResultViewerModel` 持有唯一一個；解碼是同步的，actor 因此一次只解一張。

- grid：`LazyVGrid`，格寬至少 110 pt、欄數隨寬度增加，像素尺寸為格寬 × 螢幕 scale。每格與全螢幕都顯示畫格時間。
- 全螢幕換頁時同步更新 `activeFrameID`；關閉後 grid 捲到最後看的那一張。
- 全螢幕：用 `.fullScreenCover`，滑動不會觸發導航返回。水平 `ScrollView` + `LazyHStack(spacing: 0)`（加上 `.scrollTargetLayout()`，缺少時無法定位，也不會更新目前頁）+ `.containerRelativeFrame(.horizontal)` + `.scrollTargetBehavior(.paging)`；`.scrollPosition(id:)` 初值為點選的 frame id，同時決定目前勾選對象。上限為螢幕長邊像素。
- `ImageLoader` 解碼前先檢查 `Task.isCancelled`，離屏的請求直接略過。
- grid 圖片存在 cell 的 `@State`，`.task` 載入，寫回前再檢查 `Task.isCancelled`，`onDisappear` 設為 `nil`；不另做快取。
- 全螢幕頁只在「目前頁或相鄰頁」時持有圖片：以此條件作為 `.task(id:)`，成立時載入，不成立或離屏時設為 `nil`，最多三張。

## 11. 測試

單元測試（`CaptureTimesTests`；`Timecode` 的案例隨浮水印一起實作）：

| 輸入 | 預期 |
|---|---|
| `count(1)`，0...10 | `[0]` |
| `count(3)`，0...10 | `[0, 5, 10]` |
| `count(50)`，0...1 | 最後一張剛好是 1 |
| `count(500)`，5...5 | `[5]` |
| `interval(1)`，5...5 | `[5]` |
| `interval(0.1)`，0...0.3；100...100.3 | 4 張，最後一張不超過終點 |
| `interval(1000)`，0...999.9995 | `[0]`，未滿一個間隔不多抽 |
| `count(0)`、`interval(0.0005)`、`interval(.nan)` | 空 |
| `count(500)`；`interval(0.1)`，0...49.9 | 500 張 |
| `count(501)`，0...10 與 5...5；`interval(0.1)`，0...50；`interval(0.1)`，0...1e18 | count = 501，times 為空 |
| `Timecode(59.9996)`、`(3661.5)`、`(-0.01)`、`(.nan)`、`(1e16)` | `00:01:00.000`、`01:01:01.500`、`00:00:00.000`、`00:00:00.000`、`99:59:59.999` |

單元測試（`AppModelTests`，隨 `AppModel` 一起實作）：用暫存資料夾中的假影片檔與假結果資料夾，直接設定 `session.result` 與 `path`，並 `await app.cleanup?.value` 後才檢查；保留與刪除的項目都要檢查。

| `path` 變化 | 影片 | 結果資料夾 |
|---|---|---|
| Capturing → Result（完成） | 保留 | 保留 |
| Result → Editor（捨棄） | 保留 | 刪除 |
| Result → Editor（儲存成功） | 保留 | 刪除 |
| Editor → 空（返回選片） | 刪除 | 無 |
| 在 Result 呼叫 `cancelCapture()` 或 `systemNavigated(to: [.editor])` | 保留 | 保留，`path` 不變 |

實機整合測試依 `plan.md` §7 步驟 2；另加：影像軌比音訊短、可變幀率影片、取消後立即重抽、最後一張完成時按取消、匯入中取消後改選另一支、抽取與儲存中嘗試滑動返回、拒絕圖庫權限。

## 12. 分工與共用介面

核心與畫面分開實作，只透過下列介面銜接。任一方需要改介面時先改這裡。

| 部分 | 檔案 |
|---|---|
| 核心 | `Models/`、`Services/`、`App/AppModel.swift`（含 `Route`、`Session`）、`Features/Picker/Movie.swift`、`PrivacyInfo.xcprivacy`、`FrameCapTests/`、`FrameCap.xcodeproj` |
| 畫面 | `App/FrameCapApp.swift`（含 `RootView`）、`Features/` 其餘檔案 |

畫面使用的核心介面（其餘型別見 §2、§6、§8、§10）：

```swift
AppModel()                                                       // 由 FrameCapApp 以 @State 持有，用 .environment(app) 傳遞
CaptureTimes.count(_:in:)
VideoImportService().load(_:) async throws -> SourceVideo        // 拋 ImportError 或 CancellationError
FrameExtractionService.hasSpace(for: CGSize, count: Int) -> Bool
PhotoLibraryStore().save(_:) async throws(SaveError)
actor ImageLoader { func load(_ url: URL, maxPixel: Int) -> CGImage? }   // 已取消或失敗時回傳 nil
TempFiles.removeAll()                                            // FrameCapApp 在啟動與結束時呼叫
TempFiles.remove(_:)                                             // Picker 丟棄晚到的複本
```

- 專案：手寫 `FrameCap.xcodeproj`，用 Xcode 16 以上的同步資料夾（`PBXFileSystemSynchronizedRootGroup`），新增檔案不需改專案檔。App target `FrameCap`、測試 target `FrameCapTests`、共用 scheme；iPhone 與 iPad（單一視窗，不宣告多視窗，因為所有視窗會共用同一個 `AppModel`）、iOS 18.0；bundle id 暫用 `com.example.FrameCap`。
- 介面支援繁體中文（來源語言）、英文、日文、韓文。使用者的語言都不支援時顯示英文（`developmentRegion = en`）。程式碼直接寫繁體中文當作 key，翻譯放在 `FrameCap/Localizable.xcstrings`；權限說明放在 `FrameCap/InfoPlist.xcstrings`。新增或修改文字時要同步更新翻譯。
