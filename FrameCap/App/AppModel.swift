import Observation
import UIKit

enum Route: Hashable { case editor, capturing, result }

@MainActor @Observable final class Session {
    let video: SourceVideo
    var config: CaptureConfig
    var result: ExtractionResult?
    /// 抽格時就開始評分，進結果頁後可能還沒完成。
    var recommendation: Task<Set<CapturedFrame.ID>, Never>?

    init(_ video: SourceVideo) {
        self.video = video
        config = CaptureConfig(range: video.start...video.lastFrame)
    }
}

@MainActor @Observable final class AppModel {
    private(set) var session: Session?
    private(set) var done = 0
    private(set) var total = 0
    var notice: LocalizedStringResource?
    private var captureTask: Task<Void, Never>?
    private(set) var cleanup: Task<Void, Never>?
    var path: [Route] = [] { didSet { leave(oldValue) } }

    func open(_ video: SourceVideo) {
        session = Session(video)
        path = [.editor]
    }

    func startCapture() {
        guard path == [.editor], let session else { return }
        let video = session.video, config = session.config
        done = 0
        total = CaptureTimes.count(config.mode, in: config.range)
        path = [.editor, .capturing]
        let previous = captureTask
        captureTask = Task {
            // 等舊任務釋放畫格，避免記憶體用量疊加。
            await previous?.value
            if Task.isCancelled { return }
            let (frames, feed) = AsyncStream.makeStream(of: CapturedFrame.self)
            let scoring = Task(priority: .utility) { await BestFrames.find(in: frames) }
            defer { feed.finish() }
            do {
                let r = try await FrameExtractionService().extract(
                    video, config, onFrame: { feed.yield($0) }) { done in
                    if !Task.isCancelled { self.done = done }
                }
                if Task.isCancelled { scoring.cancel(); discard([r.directory]); return }
                session.result = r
                session.recommendation = scoring
                path = [.editor, .result]
            } catch {
                scoring.cancel()
                if Task.isCancelled { return }
                path = [.editor]
                notice = message(for: error)
            }
        }
    }

    // 晚到的取消操作不可刪除剛完成的結果。
    func cancelCapture() { if path.last == .capturing { path = [.editor] } }
    func discardResult() { if path.last == .result { path = [.editor] } }

    func systemNavigated(to new: [Route]) { if path.last != .result { path = new } }

    func close(savedCount: Int) {
        guard path.last == .result else { return }
        path = [.editor]
        notice = "已將 \(savedCount) 張儲存到「照片」"
    }

    private func leave(_ old: [Route]) {
        UIApplication.shared.isIdleTimerDisabled = path.last == .capturing
        guard let session else { return }
        if old.last == .capturing, path.last != .capturing { captureTask?.cancel() }
        var unused: [URL] = []
        if old.last == .result, path.last != .result {
            session.recommendation?.cancel()
            if let r = session.result { unused.append(r.directory) }
        }
        if !old.isEmpty, path.isEmpty { unused.append(session.video.url) }
        discard(unused)
    }

    private func discard(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        cleanup = Task.detached { urls.forEach(TempFiles.remove) }
    }

    private func message(for error: any Error) -> LocalizedStringResource {
        log("extract", error)
        switch error as? ExtractionError {
        case .writeFailed: return "無法寫入圖片，請確認儲存空間足夠後再試"
        case .interrupted: return "擷取中斷，請再試一次"
        case .allFailed: return "這個區間無法取得任何畫格"
        default: return "擷取失敗，請再試一次"
        }
    }
}
