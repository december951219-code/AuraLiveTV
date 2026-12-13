import SwiftUI

/// Angel Live 风格全平台搜索页
struct SearchView: View {
    let onOpenRoom: (LiveRoom) -> Void

    @State private var keyword = ""
    @State private var selectedPlatform: LivePlatform? = nil
    @State private var results: [LiveRoom] = []
    @State private var isSearching = false
    @State private var hasSearched = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 400, maximum: 420), spacing: 40)
    ]

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("全平台搜索")
                            .font(.largeTitle.bold())
                            .foregroundColor(.white)
                        Text("支持主播昵称、游戏分类，或直接输入房间号精准定位")
                            .font(.callout)
                            .foregroundColor(.white.opacity(0.62))
                    }
                    .padding(.horizontal, 64)
                    .padding(.top, 24)

                    // 搜索框 + 触发按钮
                    HStack(spacing: 20) {
                        TextField("输入主播名、关键词或房间号...", text: $keyword)
                            .onSubmit {
                                Task { await performSearch() }
                            }

                        Button {
                            Task { await performSearch() }
                        } label: {
                            Label("搜索", systemImage: "magnifyingglass")
                        }
                        .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
                    }
                    .padding(.horizontal, 64)

                    // 平台筛选胶囊
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            platformFilterButton(title: "全部平台", platform: nil)
                            ForEach(LivePlatform.allCases) { p in
                                platformFilterButton(title: p.displayName, platform: p)
                            }
                        }
                        .padding(.horizontal, 64)
                        .padding(.vertical, 6)
                    }

                    // 搜索结果
                    if isSearching {
                        HStack {
                            Spacer()
                            VStack(spacing: 16) {
                                ProgressView().scaleEffect(1.4)
                                Text("正在并发检索 B站 / 虎牙 / 斗鱼 / 抖音...")
                                    .foregroundColor(.white.opacity(0.65))
                            }
                            .padding(.vertical, 130)
                            Spacer()
                        }
                    } else if !hasSearched {
                        VStack(spacing: 18) {
                            Image(systemName: "magnifyingglass.circle")
                                .font(.system(size: 72))
                                .foregroundColor(.white.opacity(0.32))
                            Text("输入想看的主播或游戏名开始搜索")
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 130)
                    } else if results.isEmpty {
                        VStack(spacing: 18) {
                            Image(systemName: "tray")
                                .font(.system(size: 58))
                                .foregroundColor(.white.opacity(0.4))
                            Text("未找到与「\(keyword)」相关的直播间")
                                .foregroundColor(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 130)
                    } else {
                        Text("共找到 \(results.count) 个直播间")
                            .font(.headline)
                            .foregroundColor(.white.opacity(0.75))
                            .padding(.horizontal, 64)

                        LazyVGrid(columns: gridColumns, spacing: 44) {
                            ForEach(results) { room in
                                LiveRoomCard(room: room) {
                                    onOpenRoom(room)
                                }
                            }
                        }
                        .padding(.horizontal, 64)
                        .padding(.bottom, 60)
                    }
                }
            }
        }
    }

    private func platformFilterButton(title: String, platform: LivePlatform?) -> some View {
        let isSelected = selectedPlatform == platform
        return Button {
            selectedPlatform = platform
            if hasSearched && !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await performSearch() }
            }
        } label: {
            Text(title)
                .font(.callout.weight(isSelected ? .bold : .medium))
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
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

    private func performSearch() async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        hasSearched = true
        results = await LivePlatformManager.shared.searchAllPlatforms(
            keyword: trimmed,
            selectedPlatform: selectedPlatform
        )
        isSearching = false
    }
}
