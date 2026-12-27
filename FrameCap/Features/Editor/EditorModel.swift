import AVFoundation
import Observation

@MainActor @Observable
final class EditorModel {
    private let videoURL: URL
    @ObservationIgnored private lazy var playerItem = AVPlayerItem(url: videoURL)
    @ObservationIgnored lazy var player = AVPlayer(playerItem: playerItem)
    private(set) var playhead: Double
    private(set) var isPlaying = false
    private(set) var previewFailed = false
    var isDragging = false

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var rateObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private(set) var isSeeking = false
    private var pendingSeekTime: Double?
    private var needsInitialSeek = true

    init(video: SourceVideo) {
        self.videoURL = video.url
        self.playhead = video.start
    }

    func startObserving() {
        if statusObserver == nil {
            // KVO 可能在任意執行緒觸發；@Sendable 避免 closure 繼承 MainActor 而在背景執行緒閃退
            statusObserver = playerItem.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor [weak self] in
                    self?.previewFailed = true
                    self?.pause()
                }
            }
        }
        if needsInitialSeek {
            needsInitialSeek = false
            if playhead > 0 {
                // 影片可能尚未就緒，不用完成回呼，也不佔用 isSeeking
                player.seek(to: CMTime(seconds: playhead, preferredTimescale: 90_000), toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
        if timeObserver == nil {
            let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
            timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, self.isPlaying, !self.isDragging, !self.isSeeking else { return }
                    self.playhead = time.seconds
                }
            }
        }
        if endObserver == nil {
            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: playerItem,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isPlaying = false
                    let end = self.playerItem.forwardPlaybackEndTime.seconds
                    if end.isFinite {
                        self.playhead = end
                    }
                }
            }
        }
        if rateObserver == nil {
            rateObserver = NotificationCenter.default.addObserver(
                forName: AVPlayer.rateDidChangeNotification,
                object: player,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.isSeeking else { return }
                    self.isPlaying = self.player.rate != 0
                }
            }
        }
        if failedObserver == nil {
            failedObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.failedToPlayToEndTimeNotification,
                object: playerItem,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pause()
                }
            }
        }
    }

    func stopObserving() {
        pause()
        isDragging = false
        statusObserver = nil
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        if let observer = rateObserver {
            NotificationCenter.default.removeObserver(observer)
            rateObserver = nil
        }
        if let observer = failedObserver {
            NotificationCenter.default.removeObserver(observer)
            failedObserver = nil
        }
    }

    func beginDrag(at seconds: Double) {
        isDragging = true
        pause()
        // 拖曳時先解除播放終點限制，避免拖過舊終點時被截斷
        playerItem.forwardPlaybackEndTime = .invalid
        seek(to: seconds)
    }

    func dragChanged(to seconds: Double) {
        seek(to: seconds)
    }

    func endDrag(at seconds: Double) {
        isDragging = false
        seek(to: seconds)
    }

    func togglePlay(in range: ClosedRange<Double>) {
        if isPlaying {
            pause()
            return
        }
        guard !isSeeking, !isDragging else { return }
        guard range.upperBound > range.lowerBound else { return }
        playerItem.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 90_000)

        let current = player.currentTime().seconds
        let epsilon = 1e-3
        if !current.isFinite || current < range.lowerBound - epsilon || current >= range.upperBound - epsilon {
            let start = CMTime(seconds: range.lowerBound, preferredTimescale: 90_000)
            playhead = range.lowerBound
            isPlaying = true
            isSeeking = true
            player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSeeking = false
                    if let next = self.pendingSeekTime {
                        self.pendingSeekTime = nil
                        self.performSeek(to: next)
                        return
                    }
                    guard finished else {
                        self.isPlaying = false
                        return
                    }
                    guard self.isPlaying else { return }
                    self.player.play()
                }
            }
        } else {
            isPlaying = true
            player.play()
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    private func seek(to seconds: Double) {
        playhead = seconds
        if isSeeking {
            pendingSeekTime = seconds
            return
        }
        performSeek(to: seconds)
    }

    private func performSeek(to seconds: Double) {
        isSeeking = true
        pendingSeekTime = nil
        let target = CMTime(seconds: seconds, preferredTimescale: 90_000)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSeeking = false
                if let next = self.pendingSeekTime {
                    self.pendingSeekTime = nil
                    if next != seconds {
                        self.performSeek(to: next)
                    }
                }
            }
        }
    }
}
