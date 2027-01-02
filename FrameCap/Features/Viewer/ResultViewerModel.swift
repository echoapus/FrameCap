import Foundation
import Observation

@MainActor @Observable
final class ResultViewerModel {
    private(set) var result: ExtractionResult
    var selected: Set<CapturedFrame.ID> = []
    var exportState: ExportState = .idle
    var activeFrameID: CapturedFrame.ID?
    var showDiscardConfirm = false
    /// 分析完成前為 nil。
    var recommended: Set<CapturedFrame.ID>?
    var showsRecommendedOnly = false
    /// 正在細抽時為 0...1，否則為 nil。
    private(set) var refineProgress: Double?
    private(set) var refinedIDs: Set<CapturedFrame.ID> = []
    private(set) var refineTask: Task<Void, Never>?
    var refineFailed = false
    let imageLoader = ImageLoader()

    private let recommendation: Task<Set<CapturedFrame.ID>, Never>?

    init(result: ExtractionResult, recommendation: Task<Set<CapturedFrame.ID>, Never>? = nil) {
        self.result = result
        self.recommendation = recommendation
    }

    var selectedCount: Int {
        selected.count
    }

    var visibleFrames: [CapturedFrame] {
        showsRecommendedOnly ? result.frames.filter { isRecommended($0.id) } : result.frames
    }

    /// 只看目前顯示的畫格，避免勾到被篩掉、看不見的。
    var isAllSelected: Bool {
        let frames = visibleFrames
        return !frames.isEmpty && frames.allSatisfy { selected.contains($0.id) }
    }

    var isSaving: Bool {
        exportState == .saving
    }

    var selectedURLs: [URL] {
        result.frames.filter { selected.contains($0.id) }.map(\.url)
    }

    func toggle(_ id: CapturedFrame.ID) {
        guard !isSaving else { return }
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    func toggleSelectAll() {
        guard !isSaving else { return }
        if isAllSelected {
            selected.subtract(visibleFrames.map(\.id))
        } else {
            selected.formUnion(visibleFrames.map(\.id))
        }
    }

    func isRecommended(_ id: CapturedFrame.ID) -> Bool {
        recommended?.contains(id) == true
    }

    func findRecommended() async {
        guard recommended == nil else { return }
        let found = await recommendation?.value ?? []
        if !Task.isCancelled { recommended = found }
    }

    /// 把這一格前後 0.5 秒的每一格加進結果；檔案放在結果的資料夾內，捨棄時一起刪除。
    func refine(around frame: CapturedFrame, video: SourceVideo, watermark: Bool) {
        guard refineProgress == nil, !isSaving, !refinedIDs.contains(frame.id) else { return }
        let fps = video.fps ?? 30
        let range = CaptureTimes.nearby(frame.seconds, fps: fps, in: video.start...video.lastFrame)
        let config = CaptureConfig(range: range, mode: .interval(1 / fps), watermark: watermark)
        let total = CaptureTimes.count(config.mode, in: range)
        guard FrameExtractionService.hasSpace(for: video.pixelSize, count: total) else {
            refineFailed = true
            return
        }
        refineProgress = 0
        refineTask = Task {
            defer { refineProgress = nil }
            do {
                let found = try await FrameExtractionService().extract(video, config, in: result.directory) { done in
                    self.refineProgress = Double(done) / Double(total)
                }
                if Task.isCancelled { return }
                let existing = Set(result.frames.map(\.seconds))
                result.frames = (result.frames + found.frames.filter { !existing.contains($0.seconds) })
                    .sorted { $0.seconds < $1.seconds }
                result.failedCount += found.failedCount
                refinedIDs.insert(frame.id)
                // 新畫格還沒有推薦標記，不解除篩選就看不到
                showsRecommendedOnly = false
            } catch {
                if Task.isCancelled { return }
                log("refine", error)
                refineFailed = true
            }
        }
    }

    func save(app: AppModel) {
        guard !isSaving, refineProgress == nil, !selected.isEmpty, activeFrameID == nil, !showDiscardConfirm, app.path.last == .result else { return }
        let urls = selectedURLs
        exportState = .saving
        Task {
            do throws(SaveError) {
                try await PhotoLibraryStore().save(urls)
                exportState = .idle
                activeFrameID = nil
                app.close(savedCount: urls.count)
            } catch {
                exportState = .failed(error)
            }
        }
    }

    func clearSaveError() {
        if case .failed = exportState {
            exportState = .idle
        }
    }
}
