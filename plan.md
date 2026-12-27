FrameCap -- 影片抽畫格 App 架構藍圖（MVP）
環境：SwiftUI、iOS 18+（@Observable、async AVFoundation）、無第三方依賴

1. Scope
做
選擇影片（PhotosPicker → 拷貝到 app 暫存目錄）
區間選擇：雙把手時間軸決定起訖點
間距模式二選一：
固定 N 張（區間均分；N 為取樣次數，允許不同時間點落在同一畫格）
固定間隔秒數（下限 0.1 秒，即時顯示「將產生 X 張」）
兩種模式單次上限 500 張，超過則停用開始按鈕並提示
批次抽取：進度條（已處理/總數）+ 中途取消（丟棄已抽的圖，回到 Editor）
時間戳浮水印：開關可切，烙上 HH:mm:ss.SSS（影片內的實際畫格時間 actualTime）
結果瀏覽頁：grid 總覽 + 全螢幕左右滑覽 + 多選取消勾選
輸出：勾選的 frame 直接存入圖庫（授權層級 .addOnly，不建專屬相簿）
不做（v2 backlog）
frame-by-frame 精調、縮圖軌 filmstrip
GIF / Live Photo / PDF 分鏡頁
多區間、場景偵測
ZIP 匯出
專屬相簿（需改用 .readWrite 權限）
不支援（非 backlog）
iCloud 遠端影片：不做下載進度或重試；載入失敗一律提示「無法載入影片，請先在「照片」App 下載到本機」
2. 模組劃分
┌─────────────────────────────────────────────┐
│ App 層：FrameCapApp、RootView、NavigationStack │
├─────────────────────────────────────────────┤
│ Feature 層（每個畫面一個 folder）              │
│   PickerFlow / Editor / Capturing / Viewer   │
├─────────────────────────────────────────────┤
│ Service 層（無 UI，可單測）                    │
│   VideoImportService、FrameExtractionService、│
│   WatermarkRenderer、PhotoLibraryStore       │
├────────────────────────────────────────-----─┤
│ Model 層                                     │
│   CaptureConfig、CapturedFrame、ExportState  │
└─────────────────────────────────────────────┘

單向資料流：View → @Observable Model → Service → async 回傳/進度回呼 → Model → View。

3. 檔案結構
FrameCap/
├── App/
│   ├── FrameCapApp.swift          # @main、NavigationStack
│   └── RootRouter.swift           # 畫面間導航狀態
├── Features/
│   ├── Picker/
│   │   ├── VideoPickerScreen.swift      # PhotosPicker + loadTransferable(type: Movie.self)
│   │   └── Movie.swift                  # Transferable，importing closure 內拷貝
│   ├── Editor/
│   │   ├── EditorScreen.swift           # 播放器 + 時間軸 + 間距設定
│   │   ├── EditorModel.swift            # @Observable
│   │   ├── PlayerContainerView.swift    # UIViewRepresentable 包 AVPlayerLayer
│   │   ├── RangeSlider.swift            # 雙把手時間軸
│   │   └── IntervalConfigSection.swift  # 模式切換 + 張數即時計算
│   ├── Capturing/
│   │   ├── CapturingScreen.swift        # 進度條 + 取消按鈕
│   │   └── CapturingModel.swift
│   └── Viewer/
│       ├── ResultViewerScreen.swift     # grid + 全螢幕 pager + 多選
│       └── ResultViewerModel.swift
├── Services/
│   ├── VideoImportService.swift         # 載入 AVURLAsset、驗證 video track、清 tmp
│   ├── FrameExtractionService.swift     # 批次抽 frame 管線（async + 進度回呼）、時間點計算純函式
│   ├── WatermarkRenderer.swift          # Core Graphics 烙時間碼
│   └── PhotoLibraryStore.swift          # 存圖至圖庫（addOnly）
├── Models/
│   ├── CaptureConfig.swift              # 区間 + 模式 + 參數 + 浮水印開關
│   ├── CapturedFrame.swift              # image URL + actualTime + 索引（不存 UIImage）
│   └── ExportState.swift
├── FrameCapTests/
│   └── CaptureTimesTests.swift        # 時間點計算
└── Info.plist 增補：NSPhotoLibraryAddUsageDescription

4. 關鍵資料流
4.1 匯入流程
PhotosPicker
  → loadTransferable(Movie.self)
      FileRepresentation 的 importing closure 內「同步」拷貝至 tmp/import/<uuid>.<ext>
      （closure 返回後系統即回收原檔，不可延後拷貝）
  → VideoImportService 接手拷貝後的 URL
  → AVURLAsset.loadTracks(.video) 驗證有影像軌
  → 讀 duration / naturalSize / nominalFrameRate
  → 進入 Editor

4.2 編輯流程（EditorModel）
狀態：asset、player、range: ClosedRange<Double>（秒）、config.mode、config.frameCount 或 config.intervalSeconds、watermarkOn
衍生計算（即時顯示）：
有效區間 → 以影像軌 timeRange 為準（音訊可能比影像長）：lastFrame = max(trackStart, trackEnd − 1/nominalFrameRate)，nominalFrameRate 為 0 時以 30 計（片尾時間點本身沒有畫格）；start 與 end 都限制在 trackStart...lastFrame，且 end ≥ start；以下 start / end 皆指限制後的值
起點 = 終點 → 兩種模式都只抽 1 張（取 start），畫面顯示的張數同步為 1
固定 N 張 → interval = (end − start) / max(N−1, 1)，含首尾；N=1 取 start
固定間隔 → count = floor((end − start) / interval + 1e-6) + 1（epsilon 避免 0.3/0.1 少一張）；每個時間點再取 min(t, end)，不超出區間
播放器與 slider 單向同步：slider 拖動 → player.seek（節流：前一次 seek 完成才送最新位置）；player 播放 → slider 跟隨（Cadence：只在 slider 非拖動中才反向更新）
4.3 抽取管線（FrameExtractionService）
extractFrames(asset:config:onProgress:) async throws -> ExtractionResult
ExtractionResult = frames: [CapturedFrame] + failedCount

generator 設定：requestedTimeToleranceBefore / After = .zero（預設取最近 I-frame，會重複且時間不準；代價是較慢）、appliesPreferredTrackTransform = true、dynamicRangePolicy = .forceSDR
開始前：檢查張數上限與磁碟可用空間（以估計單張大小 × 張數），不足則提示不開始
逐張排程：對每個目標時間點 try await generator.image(at:)，取得 image 與 actualTime → WatermarkRenderer 以 actualTime 烙字 → JPEG 寫入 tmp/session/<uuid>.jpg → 立刻釋放影像（同步的繪製與編碼包在 autoreleasepool）
執行位置：繪製、編碼與寫檔不在 MainActor 上執行，進度回呼才切回 MainActor
取消機制：CapturingModel 持有 Task，取消按鈕與離開畫面（含滑動返回）都呼叫同一個 cancel()，已完成則不動作；以 withTaskCancellationHandler 包住抽取，onCancel 呼叫 generator.cancelAllCGImageGeneration() 停止進行中的請求
取消判斷：每張之間、寫檔前、交出結果前都 try Task.checkCancellation()；catch 到任何錯誤先看 Task.isCancelled，已取消就不計為單張失敗，往外拋 → 清 tmp/session/ → 回 Editor
進度：onProgress(已處理, total)，已處理 = 成功 + 失敗，確保能到 100%
容錯：單張失敗記 log 並跳過；全部失敗才拋錯，其餘進結果頁並顯示「成功 X、失敗 Y」。寫檔失敗（如磁碟滿）屬整批錯誤，立即中止並清 tmp/session/，保留來源影片，回 Editor 可重試
切到背景：抽取可能被系統中斷；MVP 不做續傳，中斷時提示失敗並可重試
4.4 瀏覽與匯出
CapturedFrame[] → ResultViewer
  grid 縮圖（用縮小版 UIImage；原圖留在磁碟）
  → 多選 / 全選（預設全選）
  → 「儲存 n 張到相簿」
  → PhotoLibraryStore：
       第一次呼叫時 requestAuthorization(.addOnly)
       所有勾選的圖放進同一次 PHPhotoLibrary.shared().performChanges，在 change block 內逐張呼叫 PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL:, options: nil)（不用 creationRequestForAssetFromImage：它可能回傳 nil，其餘圖仍會存入，重試就會重複）
       整批成功或整批失敗，重試不會產生重複照片
       儲存期間停用儲存按鈕與返回
  → 成功 → 清空導航 path 回選片頁並清 tmp；失敗 → 保留檔案，可整批重試

4.5 浮水印（WatermarkRenderer）
在寫檔前 render：UIGraphicsImageRenderer 以原圖像素尺寸繪製，format.scale = 1（預設螢幕 scale 會把 4K 放大 3 倍）、format.preferredRange = .standard，右下角畫半透明黑底圓角 rect + monospaced 數字 HH:mm:ss.SSS
字級隨解析度等比（例如依寬度 1080p 對應某 pt，4K 等比放大），避免 4K 圖上字太小
5. 狀態與導航
RootRouter：enum Route { editor, capturing, result }，用 NavigationStack path；Route 不帶資料，由 Root 持有唯一的 Session 物件（來源影片、開始抽取時凍結的 CaptureConfig、ExtractionResult）並傳給各畫面
抽取完成時以 result 取代 path 中的 capturing，結果頁按返回直接回 Editor
Session 概念：一次匯入影片到匯出完成為一個 session；返回選片頁或匯出成功才清整個 tmp（Editor push 到 Capturing 不算離開，來源影片仍在使用）；App 啟動時清殘留
暫存檔分兩層：tmp/import/ 的來源影片跟著 session；tmp/session/ 的抽取圖跟著單次抽取，取消、整批失敗、從結果頁返回 Editor、開始新抽取前都只清這層
所有 Service 是 struct/class、無 UI 狀態，注入 method 參數即可，不需要全域 singleton
6. 風險與對策
風險	對策
批次抽取記憶體爆	逐張落磁碟、立即釋放；grid 只載縮圖
取消不即時	逐張排程 + Task.checkCancellation() + withTaskCancellationHandler 觸發 cancelAllCGImageGeneration()
張數過多/磁碟不足	上限 500 張 + 開始前檢查可用空間
HDR 影片色彩異常	generator 設 SDR policy（dynamicRangePolicy = .forceSDR）
直式影片旋轉	只設 appliesPreferredTrackTransform = true，不再手動修正（否則轉兩次）
權限被拒	儲存按鈕偵測 .denied → 導去設定的深連結
picker 臨時檔失效	在 importing closure 內同步拷貝進沙盒
純音訊/損毀檔	匯入階段驗 video track，提前擋
選到 iCloud 影片	PhotosPicker 無法濾除，系統可能自行下載；只顯示通用載入中 + 可取消，失敗顯示上述提示
7. 實作順序與驗證
1. 時間點計算純函式 + 測試：N=1、起點=終點（含兩者皆為片長）、終點=片長、0.3/0.1、超過上限、影像軌比音訊短
2. 技術驗證（實機、4K HDR 直式影片，僅用最簡測試畫面）
   2a. 10 張：匯入（PhotosPicker 設 preferredItemEncoding: .current，避免轉檔影響 HDR 驗證）→ 零容差抽取 → 烙浮水印 → 存圖庫，確認方向與色彩
   2b. 500 張：量總耗時、記憶體峰值、取消反應時間，並一次存入 500 張
   2c. 失敗路徑：抽取中取消後重抽、寫檔失敗、存圖庫失敗後重試，確認暫存檔清理正確且沒有重複照片
   2b 不通過時才調整：太慢 → 比較 images(for:) 或降低張數上限；一次存 500 張失敗 → 改分批儲存並記錄已存項目
3. Session 與導航骨架
4. 時間軸與瀏覽頁 UI；瀏覽頁完成後以 500 張快速捲動，確認記憶體不持續成長

8. 待補清單（做到該功能時處理）
Editor：播放頭 currentTime 與選取區間分開，播放只更新播放頭，不改動起訖點
Capturing：抽取前暫停播放器；抽取期間停用自動鎖屏，結束後復原
浮水印：字級改以旋轉後影像的短邊為基準，橫直影片一致
Viewer：縮圖與全螢幕圖都用 ImageIO 降採樣，全螢幕只保留目前與相鄰頁
權限：.restricted 顯示無法授權的說明，不導去設定
上架前：新增 PrivacyInfo.xcprivacy，宣告磁碟空間 API（NSPrivacyAccessedAPICategoryDiskSpace）
