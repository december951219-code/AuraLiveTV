import SwiftUI

/// 单个正在屏幕上滚动的弹幕轨道项
struct ActiveDanmakuItem: Identifiable {
    let id = UUID()
    let message: DanmakuMessage
    let trackIndex: Int
    let startTime: TimeInterval
    let duration: TimeInterval
    let estimatedWidth: CGFloat
}

/// 高性能 60fps 滚动弹幕引擎
@MainActor
final class DanmakuOverlayController: ObservableObject {
    @Published private(set) var activeItems: [ActiveDanmakuItem] = []

    private var trackReleaseTime: [Int: TimeInterval] = [:]
    private let maxVisibleItems = 60

    func enqueue(_ message: DanmakuMessage, fontSize: CGFloat, maxTracks: Int, speedMultiplier: Double) {
        let now = Date().timeIntervalSinceReferenceDate
        pruneExpired(now: now)

        let tracks = max(1, maxTracks)
        let charWidth = fontSize * 0.95
        let estimatedWidth = max(120, CGFloat(message.content.count) * charWidth + 40)
        let baseDuration = Double.random(in: 8.5...11.0) / max(0.5, speedMultiplier)

        // 寻找最先空闲的轨道，避免弹幕文字重叠
        var chosenTrack = 0
        var earliestRelease = TimeInterval.greatestFiniteMagnitude
        for track in 0..<tracks {
            let release = trackReleaseTime[track] ?? 0
            if release <= now {
                chosenTrack = track
                break
            }
            if release < earliestRelease {
                earliestRelease = release
                chosenTrack = track
            }
        }

        // 估算该条弹幕头部完全离开右边界所需时间
        let screenWidth: CGFloat = 1920
        let enterRatio = Double((estimatedWidth + 80) / (screenWidth + estimatedWidth))
        trackReleaseTime[chosenTrack] = now + baseDuration * enterRatio

        let item = ActiveDanmakuItem(
            message: message,
            trackIndex: chosenTrack,
            startTime: now,
            duration: baseDuration,
            estimatedWidth: estimatedWidth
        )
        activeItems.append(item)

        if activeItems.count > maxVisibleItems {
            activeItems.removeFirst(activeItems.count - maxVisibleItems)
        }
    }

    func clear() {
        activeItems.removeAll()
        trackReleaseTime.removeAll()
    }

    func pruneExpired(now: TimeInterval) {
        activeItems.removeAll { (now - $0.startTime) > ($0.duration + 0.5) }
    }
}

/// 实时弹幕渲染浮层（叠加在播放器之上，不拦截遥控器焦点）
struct DanmakuOverlayView: View {
    @ObservedObject var controller: DanmakuOverlayController
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        if settings.danmakuEnabled {
            GeometryReader { geometry in
                let areaHeight = geometry.size.height * settings.danmakuArea.heightRatio
                let lineSpacing = settings.danmakuFontSize.pointSize + 16

                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    ZStack(alignment: .topLeading) {
                        ForEach(controller.activeItems) { item in
                            let elapsed = now - item.startTime
                            let progress = elapsed / item.duration
                            if progress >= 0 && progress <= 1.05 {
                                let totalDistance = geometry.size.width + item.estimatedWidth + 120
                                let xPos = geometry.size.width + 40 - CGFloat(progress) * totalDistance
                                let yPos = 24 + CGFloat(item.trackIndex) * lineSpacing

                                if yPos + lineSpacing <= areaHeight {
                                    Text(item.message.content)
                                        .font(.system(size: settings.danmakuFontSize.pointSize, weight: .semibold))
                                        .foregroundColor(item.message.color)
                                        .shadow(color: .black.opacity(0.88), radius: 2, x: 1.5, y: 1.5)
                                        .lineLimit(1)
                                        .fixedSize()
                                        .position(x: xPos + item.estimatedWidth / 2, y: yPos)
                                }
                            }
                        }
                    }
                    .frame(width: geometry.size.width, height: areaHeight, alignment: .topLeading)
                    .clipped()
                }
            }
            .opacity(settings.danmakuOpacity)
            .allowsHitTesting(false)
        }
    }
}
