import AVFoundation
import Observation

@MainActor @Observable
final class EditorModel {
    let player: AVPlayer
    private let playerItem: AVPlayerItem
    private(set) var playhead: Double
    private(set) var isPlaying = false
    var isDragging = false

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var isSeeking = false
    private var pendingSeekTime: Double?

    init(video: SourceVideo) {
        let item = AVPlayerItem(url: video.url)
        self.playerItem = item
        self.player = AVPlayer(playerItem: item)
        self.playhead = video.start
    }

    func startObserving() {
        if timeObserver == nil {
            let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
            timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, !self.isDragging else { return }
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
                    self?.isPlaying = false
                }
            }
        }
    }

    func stopObserving() {
        pause()
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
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
        guard range.upperBound > range.lowerBound else { return }
        playerItem.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 90_000)

        let epsilon = 1e-3
        if playhead < range.lowerBound - epsilon || playhead >= range.upperBound - epsilon {
            let start = CMTime(seconds: range.lowerBound, preferredTimescale: 90_000)
            playhead = range.lowerBound
            isPlaying = true
            player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor [weak self] in
                    guard let self, self.isPlaying, finished else { return }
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
                    self.performSeek(to: next)
                }
            }
        }
    }
}
