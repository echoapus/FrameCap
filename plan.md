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
iCloud 遠端影片：不做下載進度或重試；載入失敗提示「無法載入影片。若影片在 iCloud，請先在「照片」App 下載到本機，並確認儲存空間足夠」；檔案已載入但沒有可用影像時另外提示
2–5. 設計
模組、流程、狀態與錯誤策略見 HLD.md；檔案結構、型別與實作細節見 LLD.md。本文件只保留範圍、風險與實作順序。
6. 風險與對策
風險	對策
批次抽取記憶體爆	逐張落磁碟、立即釋放；grid 只載縮圖
取消不即時	畫面立即返回 Editor；舊任務處理完手上那一張後自行刪除輸出
張數過多/磁碟不足	上限 500 張 + 開始前檢查可用空間（以 2 倍估算，圖庫會再複製一份）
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
   2b. 500 張：量總耗時、記憶體峰值、取消後立即重抽是否正常，並一次存入 500 張
   2c. 失敗路徑：抽取中取消後重抽、寫檔失敗、存圖庫失敗後重試，確認暫存檔清理正確且沒有重複照片
   2b 不通過時才調整：太慢 → 比較 images(for:) 或降低張數上限；一次存 500 張失敗 → 改分批儲存並記錄已存項目
3. Session 與導航骨架
4. 時間軸與瀏覽頁 UI；瀏覽頁完成後以 500 張快速捲動，確認記憶體不持續成長
