import Foundation
import Observation

@MainActor @Observable
final class ResultViewerModel {
    let result: ExtractionResult
    var selected: Set<CapturedFrame.ID>
    var exportState: ExportState = .idle
    var activeFrameID: CapturedFrame.ID?
    var showDiscardConfirm = false
    let imageLoader = ImageLoader()

    init(result: ExtractionResult) {
        self.result = result
        self.selected = Set(result.frames.map(\.id))
    }

    var selectedCount: Int {
        selected.count
    }

    var isAllSelected: Bool {
        !result.frames.isEmpty && selected.count == result.frames.count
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
            selected.removeAll()
        } else {
            selected = Set(result.frames.map(\.id))
        }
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
