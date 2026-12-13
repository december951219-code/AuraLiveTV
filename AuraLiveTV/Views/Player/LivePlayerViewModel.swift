import Foundation
import AVFoundation
import Combine

/// 直播播放器状态机（管理 AVPlayer、画质切换、线路切换、错误重试与弹幕连接）
@MainActor
final class LivePlayerViewModel: ObservableObject {
    @Published var room: LiveRoom
    @Published var playInfo: LivePlayInfo?
    @Published var selectedQualityIndex: Int = 0
    @Published var selectedLineIndex: Int = 0
    @Published var isLoading = true
    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var errorMessage: String?
    @Published var statusBanner: String?
    @Published var danmakuStatusText: String = "连接弹幕中..."

    let player = AVPlayer()
    let danmakuController = DanmakuOverlayController()

    private let danmakuClient = LiveDanmakuClient()
    private var statusObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    private var bannerTask: Task<Void, Never>?

    var currentQuality: LiveStreamQuality? {
        guard let qualities = playInfo?.qualities, qualities.indices.contains(selectedQualityIndex) else {
            return nil
        }
        return qualities[selectedQualityIndex]
    }

    var currentLine: LiveStreamLine? {
        guard let lines = currentQuality?.lines, lines.indices.contains(selectedLineIndex) else {
            return nil
        }
        return lines[selectedLineIndex]
    }

    init(room: LiveRoom) {
        self.room = room
        player.automaticallyWaitsToMinimizeStalling = true
        setupPlayerObservers()
        setupDanmakuCallbacks()
    }

    deinit {
        danmakuClient.disconnect()
        statusObserver?.invalidate()
        timeControlObserver?.invalidate()
    }

    func start() async {
        isLoading = true
        errorMessage = nil
        LibraryStore.shared.recordWatch(room)

        do {
            let info = try await LivePlatformManager.shared.fetchPlayInfo(for: room)
            self.playInfo = info
            self.room = info.room
            LibraryStore.shared.recordWatch(info.room)

            // 默认按用户偏好选择最高画质或次高画质
            if AppSettingsStore.shared.preferHighestQuality {
                selectedQualityIndex = 0
            } else {
                selectedQualityIndex = min(1, max(0, info.qualities.count - 1))
            }
            selectedLineIndex = 0

            playSelectedStream()
            danmakuClient.connect(playInfo: info)
            isLoading = false
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    func reloadAll() async {
        stopPlaybackOnly()
        await start()
    }

    func selectQuality(index: Int) {
        guard let qualities = playInfo?.qualities, qualities.indices.contains(index) else { return }
        guard index != selectedQualityIndex else { return }
        selectedQualityIndex = index
        // 尽量保留相同的线路序号
        let lineCount = qualities[index].lines.count
        selectedLineIndex = min(selectedLineIndex, max(0, lineCount - 1))
        playSelectedStream()
        showBanner("已切换画质：\(qualities[index].name)")
    }

    func selectLine(index: Int) {
        guard let lines = currentQuality?.lines, lines.indices.contains(index) else { return }
        guard index != selectedLineIndex else { return }
        selectedLineIndex = index
        playSelectedStream()
        showBanner("已切换线路：\(lines[index].name)")
    }

    func tryNextLine() {
        guard let lines = currentQuality?.lines, lines.count > 1 else {
            Task { await reloadAll() }
            return
        }
        let nextIndex = (selectedLineIndex + 1) % lines.count
        selectedLineIndex = nextIndex
        errorMessage = nil
        playSelectedStream()
        showBanner("已切换至：\(lines[nextIndex].name)")
    }

    func togglePlayPause() {
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
            showBanner("已暂停")
        } else {
            player.play()
            isPlaying = true
            showBanner("继续播放")
        }
    }

    func cleanup() {
        bannerTask?.cancel()
        danmakuClient.disconnect()
        danmakuController.clear()
        stopPlaybackOnly()
    }

    // MARK: - 私有方法

    private func stopPlaybackOnly() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObserver?.invalidate()
        statusObserver = nil
        isPlaying = false
    }

    private func playSelectedStream() {
        guard let line = currentLine else {
            errorMessage = "当前画质暂无可用线路"
            return
        }

        errorMessage = nil
        isBuffering = true

        // 注入平台防盗链所需的 HTTP Headers（Referer / User-Agent）
        let options: [String: Any] = line.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": line.headers]
        let asset = AVURLAsset(url: line.url, options: options)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 3.0

        statusObserver?.invalidate()
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] playerItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch playerItem.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.errorMessage = nil
                    self.player.play()
                    self.isPlaying = true
                case .failed:
                    self.isBuffering = false
                    let reason = playerItem.error?.localizedDescription ?? "流媒体无法解码或链接已失效"
                    self.errorMessage = "播放失败（\(line.name)）：\(reason)"
                default:
                    break
                }
            }
        }

        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func setupPlayerObservers() {
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch avPlayer.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                @unknown default:
                    break
                }
            }
        }
    }

    private func setupDanmakuCallbacks() {
        danmakuClient.onMessage = { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let settings = AppSettingsStore.shared
                guard settings.danmakuEnabled else { return }
                let areaHeight: CGFloat = 1080 * settings.danmakuArea.heightRatio
                let trackHeight = settings.danmakuFontSize.pointSize + 16
                let maxTracks = max(2, Int(areaHeight / trackHeight))
                self.danmakuController.enqueue(
                    message,
                    fontSize: settings.danmakuFontSize.pointSize,
                    maxTracks: maxTracks,
                    speedMultiplier: settings.danmakuSpeed
                )
            }
        }

        danmakuClient.onStatusChange = { [weak self] status in
            Task { @MainActor [weak self] in
                self?.danmakuStatusText = status
            }
        }
    }

    private func showBanner(_ text: String) {
        bannerTask?.cancel()
        statusBanner = text
        bannerTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled {
                statusBanner = nil
            }
        }
    }
}
