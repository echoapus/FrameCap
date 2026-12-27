# FrameCap LLD（低階設計）

對應 `HLD.md`。程式碼是介面與關鍵邏輯，尚未編譯；標示「待驗證」者須在實機技術驗證時確認。

## 1. 專案設定

- Swift 6 語言模式；Default Actor Isolation = `nonisolated`，UI 型別明確標 `@MainActor`。
- Info.plist：`NSPhotoLibraryAddUsageDescription`。
- `PrivacyInfo.xcprivacy`：`NSPrivacyAccessedAPICategoryDiskSpace`，理由 `E174.1`。
- 錯誤以 `os.Logger` 記錄，寫成 `\(String(describing: error), privacy: .public)`；否則內容會被遮成 `<private>`。

```
FrameCap/                      App target
├── App/        FrameCapApp（含 RootView）、AppModel
├── Features/
│   ├── Picker/     VideoPickerScreen、Movie
│   ├── Editor/     EditorScreen、EditorModel、PlayerContainerView（包 AVPlayerLayer）、RangeSlider、IntervalConfigSection
│   ├── Capturing/  CapturingScreen
│   └── Viewer/     ResultViewerScreen、ResultViewerModel
├── Services/   VideoImportService、FrameExtractionService、CaptureTimes、WatermarkRenderer（含 Timecode）、PhotoLibraryStore、ImageLoader、TempFiles
└── Models/     CaptureMode、CaptureConfig、SourceVideo、CapturedFrame、ExportState
FrameCapTests/                 測試 target，與 FrameCap/ 同層，不可加入 App target
```

## 2. Models

```swift
struct SourceVideo: Sendable {
    let url: URL
    let start: Double        // 影像軌起點（秒）
    let lastFrame: Double    // 可請求的最後時間點（秒），以幀率估算；可變幀率影片可能比真正最後一格早
    let pixelSize: CGSize    // 已套用 preferredTransform，寬高皆為正
}

enum CaptureMode: Equatable, Sendable { case count(Int), interval(Double) }

struct CaptureConfig: Sendable {
    var range: ClosedRange<Double>          // 初值：整段 start...lastFrame
    var mode: CaptureMode = .count(10)      // 切到間隔模式時初值 1 秒
    var watermark = false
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
}

enum ExportState: Equatable { case idle, saving, failed(SaveError) }
```

## 3. 時間點計算 `CaptureTimes`

```swift
enum CaptureTimes {
    static let maxCount = 500
    static let minInterval = 0.1

    /// 0 代表設定無效；大於 maxCount 代表超過上限（間隔模式最多回傳 maxCount + 1）。
    static func count(_ mode: CaptureMode, in r: ClosedRange<Double>) -> Int {
        let length = r.upperBound - r.lowerBound
        guard length.isFinite else { return 0 }
        switch mode {
        case .count(let n):
            guard n >= 1 else { return 0 }
            return length == 0 ? 1 : n
        case .interval(let s):
            guard s.isFinite, s >= minInterval else { return 0 }
            // 先夾限再轉 Int：損毀影片的極大片長會讓 Int(_:) 當掉
            return Int(min((length / s + 1e-6).rounded(.down), Double(maxCount))) + 1
        }
    }

    /// 設定無效或超過上限時回傳空陣列。
    static func times(_ mode: CaptureMode, in r: ClosedRange<Double>) -> [Double] {
        let n = count(mode, in: r)
        guard (1...maxCount).contains(n) else { return [] }
        let step: Double
        switch mode {
        case .count: step = (r.upperBound - r.lowerBound) / Double(max(n - 1, 1))
        case .interval(let s): step = s
        }
        return (0..<n).map { min(r.lowerBound + Double($0) * step, r.upperBound) }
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

1. `TempFiles.removeImports()`：此時沒有 session，可清掉前次取消留下的複本。
2. `try await item.loadTransferable(type: Movie.self)`；拋錯或 `nil` → 記錄原始錯誤後拋 `.loadFailed`。
3. `AVURLAsset(url:)` → `loadTracks(withMediaType: .video).first`，沒有或拋錯 → 記錄原始錯誤後拋 `.unusable`。
4. 載入 `.timeRange, .nominalFrameRate, .naturalSize, .preferredTransform`。
5. `pixelSize = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform).size`。用 `CGRect` 才會得到正的寬高；`CGSize.applying` 會讓直式影片出現負值。
6. `start`、`end` 須有限且 `end > start`，寬高須有限且大於 0，否則 `.unusable`。
7. `fps = 有限且 > 0 ? nominalFrameRate : 30`；`lastFrame = max(start, end − 1/fps)`。
8. 步驟 3 之後任何失敗或 `Task.isCancelled`，刪除複本再拋出。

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
    static func newRunDirectory() throws -> URL
    static func remove(_ url: URL)                        // 失敗只記 log
    static func removeImports()                           // 只刪 tmp/import
    static func removeAll()                               // 只刪 tmp/import 與 tmp/session；僅在 App 啟動時呼叫
}
```

## 6. 導航與 Session `AppModel`

```swift
enum Route: Hashable { case editor, capturing, result }

@MainActor @Observable final class Session {
    let video: SourceVideo
    var config: CaptureConfig        // Editor 直接編輯
    var result: ExtractionResult?
}

@MainActor @Observable final class AppModel {
    private(set) var session: Session?
    private(set) var done = 0
    private(set) var total = 0
    var notice: String?              // RootView 的 .alert：抽取失敗、已儲存 n 張
    private var captureTask: Task<Void, Never>?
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
        captureTask = Task {
            do {
                let r = try await FrameExtractionService().extract(video, config) { done in
                    if !Task.isCancelled { self.done = done }
                }
                if Task.isCancelled { TempFiles.remove(r.directory); return }
                session.result = r
                path = [.editor, .result]
            } catch {
                if Task.isCancelled { return }
                path = [.editor]
                notice = message(for: error)
            }
        }
    }

    func backToEditor() { path = [.editor] }   // Capturing 的取消、Result 的捨棄
    func close(savedCount: Int) { path = []; notice = "已儲存 \(savedCount) 張" }

    private func leave(_ old: [Route]) {
        guard let session else { return }
        if old.last == .capturing, path.last != .capturing { captureTask?.cancel() }
        if old.last == .result, path.last != .result, let r = session.result { discard(r.directory) }
        if !old.isEmpty, path.isEmpty { discard(session.video.url) }
    }

    private func discard(_ url: URL) { Task.detached { TempFiles.remove(url) } }   // 500 個檔案，不擋返回動畫
}
```

- 離開畫面的唯一判斷點是 `leave`，按鈕、返回鍵、手勢都經過它。它會刪檔，因此有自己的測試（§11）。
- `await` 之後檢查 `Task.isCancelled` 與改 `path` 都在 MainActor，中間不會插入取消。
- 正常完成時 `leave` 也會取消已結束的 Task，沒有作用。
- 每次導航只指定一次完整的 `path`，不可拆成 `removeLast()` 加 `append()`，否則會誤觸清理。
- `session` 與 `result` 離開後不設 `nil`，避免返回動畫中畫面變空白；下次 `open` 會取代。

## 7. Editor

`EditorModel`（`@MainActor @Observable`）：`player`、`playhead`、`isPlaying`、`isDragging`。

- 區間存在 `session.config.range`；播放只更新 `playhead`，不改區間。
- 拖把手：暫停播放，並以 `toleranceBefore/After: .zero` seek 到該把手位置，預覽才會與抽出的畫格一致。seek 進行中只記下最新目標，完成後若目標已變再送一次。
- 按播放：`playhead` 不在區間內或已到終點時，從起點開始。以 `playerItem.forwardPlaybackEndTime = range.upperBound` 限制終點；收到 `AVPlayerItem.didPlayToEndTimeNotification` 時設 `isPlaying = false`。起訖點重合時停用播放。
- periodic time observer：間隔 1/30 秒、`queue: .main`、`[weak self]`，closure 內用 `MainActor.assumeIsolated` 更新 `playhead`。`onAppear` 尚未註冊時才加入，`onDisappear` 暫停並移除。
- 按開始：先暫停播放器 → 空間不足則在 Editor 提示並停止 → `app.startCapture()`。
- 兩個把手可重合（抽 1 張），不可交錯。每個把手有 VoiceOver 標籤，並支援 `accessibilityAdjustableAction`，每次 0.1 秒。
- 張數顯示「將產生 X 張」；0 → 「請輸入有效數值」；超過 500 → 「上限 500 張」。

## 8. 抽取 `FrameExtractionService`

```swift
enum ExtractionError: Error { case invalidConfig, writeFailed, interrupted, allFailed }

actor FrameExtractionService {
    /// Editor 在開始前呼叫。讀不到容量時放行，由寫檔失敗處理。
    static func hasSpace(for size: CGSize, count: Int) -> Bool

    func extract(_ video: SourceVideo, _ config: CaptureConfig,
                 onProgress: @MainActor @Sendable (Int) -> Void) async throws -> ExtractionResult {
        let times = CaptureTimes.times(config.mode, in: config.range)
        guard !times.isEmpty else { throw ExtractionError.invalidConfig }

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video.url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        generator.dynamicRangePolicy = .forceSDR

        let dir = try TempFiles.newRunDirectory()
        do {
            var frames: [CapturedFrame] = []
            var failed = 0
            for (i, t) in times.enumerated() {
                try Task.checkCancellation()
                do {
                    let (image, actual) = try await generator.image(
                        at: CMTime(seconds: t, preferredTimescale: 90_000))
                    try Task.checkCancellation()
                    let url = dir.appending(path: "\(UUID().uuidString).jpg")
                    try autoreleasepool {
                        try write(config.watermark
                                  ? WatermarkRenderer().draw(actual.seconds, on: image) : image, to: url)
                    }
                    frames.append(CapturedFrame(id: UUID(), url: url, seconds: actual.seconds))
                } catch let error where Self.isFatal(error) {
                    throw error
                } catch {
                    failed += 1            // 單張解碼失敗；記 log
                }
                await onProgress(i + 1)
            }
            guard !frames.isEmpty else { throw ExtractionError.allFailed }
            return ExtractionResult(directory: dir, frames: frames, failedCount: failed)
        } catch {
            TempFiles.remove(dir)          // 到這裡已沒有人在寫檔
            throw error
        }
    }
}
```

- `isFatal`：`CancellationError`、任何 `ExtractionError`，以及 `AVError.operationInterrupted`、`.mediaServicesWereReset`（對使用者顯示為「抽取中斷」）。
- `generator` 不是 `Sendable`，因此只當區域變數使用，不存成屬性、不傳給其他方法、不在取消處理中存取。待驗證：在 actor 內 `await generator.image(at:)` 可通過 Swift 6 檢查。
- `write`：`CGImageDestination`，`UTType.jpeg`，品質 0.9。建立 destination 失敗或 `CGImageDestinationFinalize` 回傳 `false` 都拋 `.writeFailed`。未開浮水印時直接編碼，不重繪。
- `hasSpace`：需要 `寬 × 高 × 0.5 byte × 張數 × 2 + 200 MB`，與 `volumeAvailableCapacityForImportantUsage` 比較。乘 2 是因為圖庫會再複製一份。0.5 是初估值，以 10 張實測校正；檢查通過不保證足夠。

Capturing 畫面只顯示 `app.done / app.total` 與取消按鈕，隱藏返回鍵；`onAppear` 停用自動鎖屏，`onDisappear` 復原。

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

以 `UIImage(cgImage:).draw(in:)` 畫底圖；直接用 `cgContext.draw` 會上下顛倒。格式用 `UIGraphicsImageRendererFormat()`，不用依賴螢幕的 `.default()`。待驗證：在 actor 內繪製文字可通過 Swift 6 檢查。

`UIGraphicsImageRenderer`：尺寸為影像像素，`scale = 1`、`opaque = true`、`preferredRange = .standard`。
以短邊 `S` 為基準：字級 `0.035S`（等寬數字）、內距 `0.012S`、邊距 `0.02S`、圓角 `0.008S`；底色黑 55%，文字白。

## 10. Result 與儲存

```swift
enum SaveError: Error, Equatable { case denied, restricted, failed }

struct PhotoLibraryStore {
    func save(_ urls: [URL]) async throws {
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
            Logger().error("save \(urls.count) photos: \(String(describing: error), privacy: .public)")   // 需分辨磁碟滿與圖庫限制
            throw SaveError.failed
        }
    }
}
```

- 勾選：`Set<CapturedFrame.ID>`，預設全選。點縮圖開全螢幕，點角落圓圈切換勾選；全螢幕也可切換。提供「全選／全不選」。
- 傳入 `save` 的 URL 由 `result.frames.filter { selected.contains($0.id) }` 取得，維持時間順序。
- 按儲存時同步設為 `.saving`；0 張或 `.saving` 時停用儲存按鈕，`.saving` 時停用「捨棄」與勾選。任何失敗都改為 `.failed(error)`，恢復操作。
- 一律隱藏系統返回鍵；工具列「捨棄」以 `confirmationDialog` 確認後呼叫 `app.backToEditor()`。
- 成功 → `app.close(savedCount:)`，由 RootView 顯示「已儲存 n 張」。
- `.denied` → 提示並提供前往設定；`.restricted` → 只說明裝置限制；`.failed` → 保留檔案，可重試。
- `failedCount > 0` 時頂部顯示「成功 X、失敗 Y」。

縮圖與全螢幕圖共用一個 `actor ImageLoader`，以 `CGImageSourceCreateThumbnailAtIndex` 降採樣（`FromImageAlways`、`ShouldCacheImmediately`、`MaxPixelSize`）。actor 使解碼一次一張。

- grid：`LazyVGrid`，像素尺寸為格寬 × 螢幕 scale。
- 全螢幕：用 `.fullScreenCover`，滑動不會觸發導航返回。水平 `ScrollView` + `LazyHStack(spacing: 0)` + `.containerRelativeFrame(.horizontal)` + `.scrollTargetBehavior(.paging)`；`.scrollPosition(id:)` 初值為點選的 frame id，同時決定目前勾選對象。上限為螢幕長邊像素。
- `ImageLoader` 解碼前先檢查 `Task.isCancelled`，離屏的請求直接略過。
- 圖片存在 cell 的 `@State`，`.task` 載入，寫回前再檢查 `Task.isCancelled`，`onDisappear` 設為 `nil`；不另做快取。

## 11. 測試

單元測試（`CaptureTimesTests`；`Timecode` 的案例隨浮水印一起實作）：

| 輸入 | 預期 |
|---|---|
| `count(1)`，0...10 | `[0]` |
| `count(3)`，0...10 | `[0, 5, 10]` |
| `count(500)`，5...5 | `[5]` |
| `interval(1)`，5...5 | `[5]` |
| `interval(0.1)`，0...0.3 | 4 張，最後一張 ≤ 0.3 |
| `count(0)`、`interval(0.05)`、`interval(.nan)` | 空 |
| `count(500)`；`interval(0.1)`，0...49.9 | 500 張 |
| `count(501)`；`interval(0.1)`，0...50；`interval(0.1)`，0...1e18 | count = 501，times 為空 |
| `Timecode(59.9996)`、`(3661.5)`、`(-0.01)`、`(.nan)`、`(1e16)` | `00:01:00.000`、`01:01:01.500`、`00:00:00.000`、`00:00:00.000`、`99:59:59.999` |

單元測試（`AppModelTests`，隨 `AppModel` 一起實作）：用暫存資料夾中的假影片檔與假結果資料夾，直接設定 `session.result` 與 `path`。刪除是非同步的，預期刪除的項目最多等 1 秒。

| `path` 變化 | 影片 | 結果資料夾 |
|---|---|---|
| Capturing → Result（完成） | 保留 | 保留 |
| Result → Editor（捨棄） | 保留 | 刪除 |
| Result → 空（儲存成功） | 刪除 | 刪除 |
| Editor → 空（返回選片） | 刪除 | 無 |

實機整合測試依 `plan.md` §7 步驟 2；另加：影像軌比音訊短、可變幀率影片、取消後立即重抽、最後一張完成時按取消、匯入中取消後改選另一支、抽取與儲存中嘗試滑動返回、拒絕圖庫權限。
