import SwiftUI

/// Angel Live 风格左右分栏设置中心
struct SettingsView: View {
    @ObservedObject private var settings = AppSettingsStore.shared
    @ObservedObject private var library = LibraryStore.shared

    enum SettingsTab: String, CaseIterable, Identifiable {
        case playback = "播放与画质"
        case danmaku = "弹幕样式"
        case sync = "iCloud 同步"
        case account = "平台 Cookie"
        case about = "关于软件"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .playback: return "play.tv"
            case .danmaku: return "captions.bubble"
            case .sync: return "icloud"
            case .account: return "key.fill"
            case .about: return "info.circle"
            }
        }
    }

    @State private var selectedTab: SettingsTab = .playback

    private let opacityOptions: [(String, Double)] = [
        ("45%", 0.45),
        ("70%", 0.70),
        ("85%", 0.85),
        ("100%", 1.0)
    ]

    private let speedOptions: [(String, Double)] = [
        ("慢速", 0.75),
        ("标准", 1.0),
        ("快速", 1.35)
    ]

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            HStack(alignment: .top, spacing: 0) {
                // 左侧设置分类栏
                VStack(alignment: .leading, spacing: 14) {
                    Text("设置")
                        .font(.largeTitle.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.top, 28)
                        .padding(.bottom, 16)

                    ForEach(SettingsTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: tab.icon)
                                    .frame(width: 28)
                                Text(tab.rawValue)
                                    .font(.callout.weight(isSelected ? .bold : .medium))
                                Spacer()
                            }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 16)
                            .background(isSelected ? Color.accentColor : Color.white.opacity(0.06))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.card)
                        .padding(.horizontal, 20)
                    }

                    Spacer()
                }
                .frame(width: 380)
                .background(.ultraThinMaterial)
                .overlay(
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 1),
                    alignment: .trailing
                )

                // 右侧设置详情卡片
                NavigationStack {
                    Form {
                        switch selectedTab {
                        case .playback:
                            Section("画质与解码偏好") {
                                Toggle("默认优先选择最高原画画质", isOn: $settings.preferHighestQuality)
                                HStack {
                                    Text("播放器引擎")
                                    Spacer()
                                    Text("Apple TV 原生 AVPlayer (HLS 硬件解码)")
                                        .foregroundColor(.secondary)
                                }
                            }
                        case .danmaku:
                            Section("实时弹幕外观") {
                                Toggle("开启实时弹幕", isOn: $settings.danmakuEnabled)
                                Picker("弹幕字号", selection: $settings.danmakuFontSize) {
                                    ForEach(DanmakuFontSize.allCases) { size in
                                        Text(size.title).tag(size)
                                    }
                                }
                                Picker("显示区域", selection: $settings.danmakuArea) {
                                    ForEach(DanmakuDisplayArea.allCases) { area in
                                        Text(area.title).tag(area)
                                    }
                                }
                                Picker("弹幕透明度", selection: $settings.danmakuOpacity) {
                                    ForEach(opacityOptions, id: \.1) { title, value in
                                        Text(title).tag(value)
                                    }
                                }
                                Picker("滚动速度", selection: $settings.danmakuSpeed) {
                                    ForEach(speedOptions, id: \.1) { title, value in
                                        Text(title).tag(value)
                                    }
                                }
                            }
                        case .sync:
                            Section("收藏夹与历史同步") {
                                Toggle("启用 iCloud Key-Value 同步", isOn: $settings.iCloudSyncEnabled)
                                HStack {
                                    Text("当前状态")
                                    Spacer()
                                    Text(library.lastSyncMessage)
                                        .foregroundColor(.secondary)
                                }
                                Button("立即手动同步") {
                                    library.triggerManualICloudSync()
                                }
                            }
                        case .account:
                            Section("自定义平台 Cookie（可选）") {
                                TextField("B站 Cookie（如 SESSDATA=...; buvid3=...）", text: $settings.bilibiliCookie)
                                TextField("抖音 Cookie（如 ttwid=...）", text: $settings.douyinCookie)
                            }
                        case .about:
                            Section("AuraLiveTV for Apple TV") {
                                HStack {
                                    Text("应用版本")
                                    Spacer()
                                    Text("1.0.0 (tvOS)")
                                        .foregroundColor(.secondary)
                                }
                                HStack {
                                    Text("支持平台")
                                    Spacer()
                                    Text("哔哩哔哩 · 虎牙 · 斗鱼 · 抖音")
                                        .foregroundColor(.secondary)
                                }
                                HStack {
                                    Text("交互提示")
                                    Spacer()
                                    Text("播放中按右键快速切画质，按确认键开底栏")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 44)
                    .padding(.vertical, 24)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
