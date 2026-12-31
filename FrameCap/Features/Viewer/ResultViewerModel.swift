import Foundation
import Observation

@MainActor @Observable
final class ResultViewerModel {
    let result: ExtractionResult
    var selected: Set<CapturedFrame.ID> = []
    var exportState: ExportState = .idle
    var activeFrameID: CapturedFrame.ID?
    var showDiscardConfirm = false
    /// 分析完成前為 nil。
    var recommended: Set<CapturedFrame.ID>?
    var showsRecommendedOnly = false
    let imageLoader = ImageLoader()

    init(result: ExtractionResult) {
        self.result = result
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
        let found = await BestFrames.find(in: result.frames)
        if !Task.isCancelled { recommended = found }
    }

    func save(app: AppModel) {
        guard !isSaving, !selected.isEmpty, activeFrameID == nil, !showDiscardConfirm, app.path.last == .result else { return }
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
