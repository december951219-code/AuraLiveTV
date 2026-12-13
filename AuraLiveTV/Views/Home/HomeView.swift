import SwiftUI

/// Angel Live 风格平台精选首页：
/// 顶部 4 张大尺寸品牌渐变平台卡片 + 房间号直达 + 下方全平台精选热门直播网格
struct HomeView: View {
    let onOpenRoom: (LiveRoom) -> Void
    let onSelectPlatform: (LivePlatform) -> Void

    @State private var rooms: [LiveRoom] = []
    @State private var selectedFilter: LivePlatform? = nil
    @State private var currentPage = 1
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var showDirectSheet = false
    @State private var directPlatform: LivePlatform = .bilibili
    @State private var directRoomId: String = ""

    private let gridColumns = [
        GridItem(.adaptive(minimum: 400, maximum: 420), spacing: 40)
    ]

    var filteredRooms: [LiveRoom] {
        guard let filter = selectedFilter else { return rooms }
        return rooms.filter { $0.platform == filter }
    }

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            ScrollView {
                VStack(alignment: .leading, spacing: 42) {
                    // 顶部品牌欢迎栏
                    HStack(alignment: .center, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("AuraLive")
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("聚合 B站 · 虎牙 · 斗鱼 · 抖音 — 沉浸式 Apple TV 直播体验")
                                .font(.callout)
                                .foregroundColor(.white.opacity(0.65))
                        }

                        Spacer()

                        Button {
                            showDirectSheet = true
                        } label: {
                            Label("房间号直达", systemImage: "number.circle.fill")
                        }

                        Button {
                            Task { await loadInitial(force: true) }
                        } label: {
                            Label("刷新推荐", systemImage: "arrow.clockwise")
                        }
                    }
                    .padding(.horizontal, 64)
                    .padding(.top, 24)

                    // Angel Live 标志性平台卡片墙（点击直接进入该平台分区大厅）
                    VStack(alignment: .leading, spacing: 18) {
                        Text("直播平台")
                            .font(.title3.bold())
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.horizontal, 64)

                        HStack(spacing: 30) {
                            ForEach(LivePlatform.allCases) { platform in
                                platformHeroCard(platform)
                            }
                        }
                        .padding(.horizontal, 64)
                    }

                    // 精选推荐标题与快速筛选胶囊
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(spacing: 16) {
                            Text("正在热播")
                                .font(.title3.bold())
                                .foregroundColor(.white.opacity(0.9))

                            Spacer()

                            filterPill(title: "全部", platform: nil)
                            ForEach(LivePlatform.allCases) { p in
                                filterPill(title: p.shortName, platform: p)
                            }
                        }
                        .padding(.horizontal, 64)

                        if isLoading && rooms.isEmpty {
                            HStack {
                                Spacer()
                                VStack(spacing: 18) {
                                    ProgressView().scaleEffect(1.4)
                                    Text("正在获取热门直播...")
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                .padding(.vertical, 120)
                                Spacer()
                            }
                        } else if let error = errorMessage, filteredRooms.isEmpty {
                            VStack(spacing: 20) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 52))
                                    .foregroundColor(.orange)
                                Text(error)
                                    .foregroundColor(.white.opacity(0.75))
                                Button("重新加载") {
                                    Task { await loadInitial(force: true) }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 100)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 46) {
                                ForEach(filteredRooms) { room in
                                    LiveRoomCard(room: room) {
                                        onOpenRoom(room)
                                    }
                                }
                            }
                            .padding(.horizontal, 64)

                            HStack {
                                Spacer()
                                Button {
                                    Task { await loadMore() }
                                } label: {
                                    if isLoading {
                                        ProgressView()
                                    } else {
                                        Label("加载更多热播", systemImage: "chevron.down.circle")
                                    }
                                }
                                .disabled(isLoading)
                                Spacer()
                            }
                            .padding(.vertical, 36)
                        }
                    }
                }
            }
        }
        .task {
            if rooms.isEmpty {
                await loadInitial(force: false)
            }
        }
        .sheet(isPresented: $showDirectSheet) {
            directRoomSheetView
        }
    }

    private func platformHeroCard(_ platform: LivePlatform) -> some View {
        Button {
            onSelectPlatform(platform)
        } label: {
            ZStack(alignment: .bottomLeading) {
                AngelTheme.platformGradient(platform)

                // 背景装饰大图标
                HStack {
                    Spacer()
                    Image(systemName: platform.systemImage)
                        .font(.system(size: 92, weight: .bold))
                        .foregroundColor(.white.opacity(0.18))
                        .offset(x: 16, y: -14)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: platform.systemImage)
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Text(platform.displayName)
                        .font(.title3.bold())
                        .foregroundColor(.white)
                    Text("进入分区大厅 →")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.82))
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.card)
    }

    private func filterPill(title: String, platform: LivePlatform?) -> some View {
        let isSelected = selectedFilter == platform
        return Button {
            selectedFilter = platform
        } label: {
            Text(title)
                .font(.callout.weight(isSelected ? .bold : .medium))
                .padding(.horizontal, 22)
                .padding(.vertical, 9)
                .background(
                    isSelected
                        ? (platform?.accentColor ?? Color.white.opacity(0.95))
                        : Color.white.opacity(0.10)
                )
                .foregroundColor(isSelected && platform == nil ? .black : .white)
                .clipShape(Capsule())
        }
        .buttonStyle(.card)
    }

    private var directRoomSheetView: some View {
        VStack(spacing: 32) {
            Text("房间号直达")
                .font(.title2.bold())

            HStack(spacing: 18) {
                ForEach(LivePlatform.allCases) { p in
                    Button {
                        directPlatform = p
                    } label: {
                        Text(p.displayName)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(directPlatform == p ? p.accentColor : Color.white.opacity(0.14))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.card)
                }
            }

            TextField("请输入 \(directPlatform.shortName) 房间号", text: $directRoomId)
                .frame(maxWidth: 700)

            HStack(spacing: 24) {
                Button("立即观看") {
                    let trimmed = directRoomId.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let room = LiveRoom(
                        platform: directPlatform,
                        roomId: trimmed,
                        title: "\(directPlatform.shortName) 房间 \(trimmed)",
                        streamerName: "加载中...",
                        avatarURL: "",
                        coverURL: "",
                        viewerCount: 0,
                        areaName: directPlatform.shortName,
                        isLive: true
                    )
                    showDirectSheet = false
                    onOpenRoom(room)
                }
                .disabled(directRoomId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("取消", role: .cancel) {
                    showDirectSheet = false
                }
            }
        }
        .padding(60)
    }

    private func loadInitial(force: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        currentPage = 1
        let fetched = await LivePlatformManager.shared.fetchAggregatedRecommendations(page: 1)
        if fetched.isEmpty {
            errorMessage = "暂未获取到推荐直播，请检查 Apple TV 网络连接"
        } else {
            rooms = fetched
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading else { return }
        isLoading = true
        let nextPage = currentPage + 1
        let more = await LivePlatformManager.shared.fetchAggregatedRecommendations(page: nextPage)
        let existingIds = Set(rooms.map(\.id))
        let uniqueMore = more.filter { !existingIds.contains($0.id) }
        if !uniqueMore.isEmpty {
            rooms.append(contentsOf: uniqueMore)
            currentPage = nextPage
        }
        isLoading = false
    }
}
