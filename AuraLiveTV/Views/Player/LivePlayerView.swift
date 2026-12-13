import SwiftUI
import UIKit
import AVFoundation

/// 原生 AVPlayerLayer 视图包装（全屏硬解，把遥控器焦点交给自定义 Angel Live 风格控制面板）
struct AVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class PlayerContainerUIView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

/// Angel Live 风格全屏直播播放器：
/// 底部极简悬浮毛玻璃控制栏 + 右侧毛玻璃滑出抽屉（画质切换 / 播放线路切换 / 弹幕设置）
struct LivePlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: LivePlayerViewModel
    @ObservedObject private var settings = AppSettingsStore.shared
    @ObservedObject private var library = LibraryStore.shared

    enum ActiveDrawer: Equatable {
        case none
        case quality
        case line
        case danmaku
    }

    enum ControlFocus: Hashable {
        case wakeButton
        case playPause
        case refresh
        case favorite
        case danmakuQuickToggle
        case openQualityDrawer
        case openLineDrawer
        case openDanmakuDrawer
        case drawerItem(String)
        case nextLineError
    }

    @State private var showControls = true
    @State private var activeDrawer: ActiveDrawer = .none
    @State private var hideControlsTask: Task<Void, Never>?
    @FocusState private var focusedControl: ControlFocus?

    init(room: LiveRoom) {
        _viewModel = StateObject(wrappedValue: LivePlayerViewModel(room: room))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // 1. 全屏硬解直播画面
            AVPlayerLayerView(player: viewModel.player)
                .ignoresSafeArea()

            // 2. 60fps 实时弹幕层
            DanmakuOverlayView(controller: viewModel.danmakuController, settings: settings)
                .ignoresSafeArea()

            // 3. 沉浸观看态焦点接收器（按确认键或方向键立即呼出底部悬浮栏）
            if !showControls && activeDrawer == .none && viewModel.errorMessage == nil {
                Button {
                    revealControls()
                } label: {
                    Color.clear
                }
                .buttonStyle(.plain)
                .focused($focusedControl, equals: .wakeButton)
                .onMoveCommand { direction in
                    if direction == .right {
                        openDrawer(.quality)
                    } else {
                        revealControls()
                    }
                }
            }

            // 4. 加载/缓冲毛玻璃指示器
            if viewModel.isLoading || viewModel.isBuffering {
                VStack(spacing: 16) {
                    ProgressView().scaleEffect(1.5)
                    Text(viewModel.isLoading ? "正在解析直播流..." : "正在缓冲...")
                        .font(.callout.weight(.medium))
                        .foregroundColor(.white.opacity(0.92))
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }

            // 5. 顶部操作反馈胶囊（切画质/切线路/暂停时淡入淡出）
            if let banner = viewModel.statusBanner {
                VStack {
                    Text(banner)
                        .font(.callout.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 42)
                    Spacer()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 6. 播流失败 / 主播未开播提示
            if let error = viewModel.errorMessage {
                errorOverlayView(error)
            }

            // 7. Angel Live 风格底部悬浮毛玻璃控制栏
            if showControls && activeDrawer == .none && viewModel.errorMessage == nil {
                angelBottomHUD
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // 8. Angel Live 风格右侧毛玻璃滑出抽屉（画质 / 线路 / 弹幕设置）
            if activeDrawer != .none && viewModel.errorMessage == nil {
                HStack {
                    Spacer()
                    rightGlassDrawer
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                .ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.24), value: showControls)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: activeDrawer)
        .animation(.easeInOut(duration: 0.2), value: viewModel.statusBanner)
        .onPlayPauseCommand {
            viewModel.togglePlayPause()
            if activeDrawer == .none {
                revealControls()
            }
        }
        .onExitCommand {
            // Angel Live 经典三段式返回：先关抽屉 -> 再藏控制栏 -> 最后退出直播间
            if activeDrawer != .none {
                activeDrawer = .none
                revealControls()
            } else if showControls {
                hideControls()
            } else {
                viewModel.cleanup()
                dismiss()
            }
        }
        .task {
            await viewModel.start()
            focusedControl = .openQualityDrawer
            scheduleAutoHideControls()
        }
        .onDisappear {
            hideControlsTask?.cancel()
            viewModel.cleanup()
        }
    }

    // MARK: - 底部悬浮毛玻璃信息与控制栏

    private var angelBottomHUD: some View {
        VStack {
            // 顶部轻微渐变提示（仅展示当前弹幕连接状态）
            HStack {
                Spacer()
                Text(viewModel.danmakuStatusText)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.68))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.35), in: Capsule())
            }
            .padding(.horizontal, 56)
            .padding(.top, 36)

            Spacer()

            // Angel Live 经典悬浮圆角大毛玻璃底栏
            VStack(spacing: 22) {
                // 上半行：主播头像 + 标题 + 平台/在线/当前画质线路徽章
                HStack(spacing: 20) {
                    streamerAvatar
                        .frame(width: 60, height: 60)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1.5))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            PlatformBadge(platform: viewModel.room.platform)
                            Text(viewModel.room.title)
                                .font(.title3.bold())
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        HStack(spacing: 18) {
                            Label(viewModel.room.streamerName, systemImage: "person.fill")
                            if viewModel.room.viewerCount > 0 {
                                Label(viewModel.room.formattedViewerCount, systemImage: "flame.fill")
                            }
                            if let quality = viewModel.currentQuality, let line = viewModel.currentLine {
                                Label("\(quality.name) · \(line.name)", systemImage: "sparkles.tv")
                                    .foregroundColor(.cyan)
                            }
                        }
                        .font(.callout)
                        .foregroundColor(.white.opacity(0.8))
                    }

                    Spacer()
                }

                Divider().background(Color.white.opacity(0.16))

                // 下半行：极简图标控制按钮组
                HStack(spacing: 18) {
                    hudActionButton(
                        title: viewModel.isPlaying ? "暂停" : "播放",
                        icon: viewModel.isPlaying ? "pause.fill" : "play.fill",
                        focus: .playPause
                    ) {
                        viewModel.togglePlayPause()
                        scheduleAutoHideControls()
                    }

                    hudActionButton(
                        title: "刷新流",
                        icon: "arrow.clockwise",
                        focus: .refresh
                    ) {
                        Task { await viewModel.reloadAll() }
                        scheduleAutoHideControls()
                    }

                    hudActionButton(
                        title: library.isFavorite(viewModel.room) ? "已收藏" : "收藏",
                        icon: library.isFavorite(viewModel.room) ? "heart.fill" : "heart",
                        tint: library.isFavorite(viewModel.room) ? .pink : nil,
                        focus: .favorite
                    ) {
                        library.toggleFavorite(viewModel.room)
                        scheduleAutoHideControls()
                    }

                    hudActionButton(
                        title: settings.danmakuEnabled ? "弹幕开" : "弹幕关",
                        icon: settings.danmakuEnabled ? "captions.bubble.fill" : "captions.bubble",
                        tint: settings.danmakuEnabled ? .cyan : nil,
                        focus: .danmakuQuickToggle
                    ) {
                        settings.danmakuEnabled.toggle()
                        scheduleAutoHideControls()
                    }

                    Spacer()

                    // 画质、线路、弹幕设置三大右侧抽屉入口
                    hudActionButton(
                        title: viewModel.currentQuality?.name ?? "画质",
                        icon: "4k.tv",
                        tint: .accentColor,
                        focus: .openQualityDrawer
                    ) {
                        openDrawer(.quality)
                    }

                    hudActionButton(
                        title: "切换线路",
                        icon: "antenna.radiowaves.left.and.right",
                        tint: .green,
                        focus: .openLineDrawer
                    ) {
                        openDrawer(.line)
                    }

                    hudActionButton(
                        title: "弹幕设置",
                        icon: "slider.horizontal.3",
                        focus: .openDanmakuDrawer
                    ) {
                        openDrawer(.danmaku)
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
            )
            .padding(.horizontal, 56)
            .padding(.bottom, 44)
        }
        .ignoresSafeArea()
        .onChange(of: focusedControl) { _ in
            if showControls && activeDrawer == .none {
                scheduleAutoHideControls()
            }
        }
    }

    private func hudActionButton(
        title: String,
        icon: String,
        tint: Color? = nil,
        focus: ControlFocus,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.callout.bold())
                Text(title)
                    .font(.callout.weight(.semibold))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background((tint ?? Color.white).opacity(tint == nil ? 0.14 : 0.30))
            .foregroundColor(.white)
            .clipShape(Capsule())
        }
        .buttonStyle(.card)
        .focused($focusedControl, equals: focus)
    }

    // MARK: - 右侧 Angel Live 风格毛玻璃抽屉面板

    private var rightGlassDrawer: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text(drawerTitle)
                    .font(.title2.bold())
                    .foregroundColor(.white)
                Spacer()
                Text("按返回键关闭")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
            .padding(.top, 52)

            Divider().background(Color.white.opacity(0.15))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    switch activeDrawer {
                    case .quality:
                        qualityDrawerContent
                    case .line:
                        lineDrawerContent
                    case .danmaku:
                        danmakuDrawerContent
                    case .none:
                        EmptyView()
                    }
                }
                .padding(.vertical, 8)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 36)
        .frame(width: 520)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .overlay(
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 1),
            alignment: .leading
        )
    }

    private var drawerTitle: String {
        switch activeDrawer {
        case .quality: return "清晰度切换"
        case .line: return "播放线路切换"
        case .danmaku: return "实时弹幕设置"
        case .none: return ""
        }
    }

    @ViewBuilder
    private var qualityDrawerContent: some View {
        if let qualities = viewModel.playInfo?.qualities, !qualities.isEmpty {
            ForEach(Array(qualities.enumerated()), id: \.element.id) { idx, quality in
                let isSelected = idx == viewModel.selectedQualityIndex
                drawerOptionRow(
                    title: quality.name,
                    subtitle: "\(quality.lines.count) 条可用线路",
                    isSelected: isSelected,
                    accent: .accentColor,
                    focusId: "q_\(idx)"
                ) {
                    viewModel.selectQuality(index: idx)
                    activeDrawer = .none
                    hideControls()
                }
            }
        } else {
            Text("当前直播间暂无其他画质选项")
                .foregroundColor(.white.opacity(0.6))
        }
    }

    @ViewBuilder
    private var lineDrawerContent: some View {
        if let lines = viewModel.currentQuality?.lines, !lines.isEmpty {
            ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                let isSelected = idx == viewModel.selectedLineIndex
                drawerOptionRow(
                    title: line.name,
                    subtitle: line.format == .hls ? "Apple TV 硬件解码推荐 (HLS)" : "备用流格式",
                    isSelected: isSelected,
                    accent: .green,
                    focusId: "l_\(idx)"
                ) {
                    viewModel.selectLine(index: idx)
                    activeDrawer = .none
                    hideControls()
                }
            }
        } else {
            Text("当前画质暂无其他播放线路")
                .foregroundColor(.white.opacity(0.6))
        }
    }

    @ViewBuilder
    private var danmakuDrawerContent: some View {
        drawerOptionRow(
            title: settings.danmakuEnabled ? "弹幕显示：已开启" : "弹幕显示：已关闭",
            subtitle: "点击切换实时弹幕开关",
            isSelected: settings.danmakuEnabled,
            accent: .cyan,
            focusId: "dm_toggle"
        ) {
            settings.danmakuEnabled.toggle()
        }

        drawerOptionRow(
            title: "弹幕字号：\(settings.danmakuFontSize.title)",
            subtitle: "点击循环切换 小 / 中 / 大",
            isSelected: false,
            accent: .cyan,
            focusId: "dm_size"
        ) {
            let all = DanmakuFontSize.allCases
            if let idx = all.firstIndex(of: settings.danmakuFontSize) {
                settings.danmakuFontSize = all[(idx + 1) % all.count]
            }
        }

        drawerOptionRow(
            title: "弹幕透明度：\(Int(settings.danmakuOpacity * 100))%",
            subtitle: "点击循环切换 45% / 70% / 85% / 100%",
            isSelected: false,
            accent: .cyan,
            focusId: "dm_opacity"
        ) {
            let steps: [Double] = [0.45, 0.70, 0.85, 1.0]
            settings.danmakuOpacity = steps.first(where: { $0 > settings.danmakuOpacity + 0.05 }) ?? steps[0]
        }

        drawerOptionRow(
            title: "显示区域：\(settings.danmakuArea.title)",
            subtitle: "点击循环切换 顶部 1/4 / 上半屏 / 全屏",
            isSelected: false,
            accent: .cyan,
            focusId: "dm_area"
        ) {
            let all = DanmakuDisplayArea.allCases
            if let idx = all.firstIndex(of: settings.danmakuArea) {
                settings.danmakuArea = all[(idx + 1) % all.count]
            }
        }

        drawerOptionRow(
            title: "滚动速度：\(speedLabel)",
            subtitle: "点击循环切换 慢速 / 标准 / 快速",
            isSelected: false,
            accent: .cyan,
            focusId: "dm_speed"
        ) {
            let steps: [Double] = [0.75, 1.0, 1.35]
            settings.danmakuSpeed = steps.first(where: { $0 > settings.danmakuSpeed + 0.05 }) ?? steps[0]
        }
    }

    private func drawerOptionRow(
        title: String,
        subtitle: String,
        isSelected: Bool,
        accent: Color,
        focusId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.callout.weight(.semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.65))
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(isSelected ? accent.opacity(0.85) : Color.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.card)
        .focused($focusedControl, equals: .drawerItem(focusId))
    }

    private var speedLabel: String {
        if settings.danmakuSpeed < 0.9 { return "慢速" }
        if settings.danmakuSpeed > 1.15 { return "快速" }
        return "标准"
    }

    @ViewBuilder
    private var streamerAvatar: some View {
        if let url = URL(string: viewModel.room.avatarURL), !viewModel.room.avatarURL.isEmpty {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    AngelTheme.platformGradient(viewModel.room.platform)
                }
            }
        } else {
            AngelTheme.platformGradient(viewModel.room.platform)
        }
    }

    // MARK: - 错误提示

    private func errorOverlayView(_ error: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 56))
                .foregroundColor(.yellow)

            Text(error)
                .font(.title3)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 860)

            HStack(spacing: 22) {
                if (viewModel.currentQuality?.lines.count ?? 0) > 1 {
                    Button {
                        viewModel.tryNextLine()
                    } label: {
                        Label("切换下一条线路", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .focused($focusedControl, equals: .nextLineError)
                }

                Button {
                    Task { await viewModel.reloadAll() }
                } label: {
                    Label("重新加载", systemImage: "arrow.clockwise")
                }

                Button {
                    viewModel.cleanup()
                    dismiss()
                } label: {
                    Label("退出房间", systemImage: "chevron.left")
                }
            }
        }
        .padding(48)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    // MARK: - 控制栏与抽屉状态切换

    private func openDrawer(_ drawer: ActiveDrawer) {
        hideControlsTask?.cancel()
        showControls = false
        activeDrawer = drawer
        switch drawer {
        case .quality:
            focusedControl = .drawerItem("q_\(viewModel.selectedQualityIndex)")
        case .line:
            focusedControl = .drawerItem("l_\(viewModel.selectedLineIndex)")
        case .danmaku:
            focusedControl = .drawerItem("dm_toggle")
        case .none:
            break
        }
    }

    private func revealControls() {
        activeDrawer = .none
        showControls = true
        focusedControl = .openQualityDrawer
        scheduleAutoHideControls()
    }

    private func hideControls() {
        hideControlsTask?.cancel()
        activeDrawer = .none
        showControls = false
        focusedControl = .wakeButton
    }

    private func scheduleAutoHideControls() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 6_500_000_000)
            if !Task.isCancelled && activeDrawer == .none {
                showControls = false
                focusedControl = .wakeButton
            }
        }
    }
}
