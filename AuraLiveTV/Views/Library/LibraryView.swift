import SwiftUI

/// Angel Live 风格收藏页（自动按「正在直播」「未开播」分组）
struct FavoritesView: View {
    let onOpenRoom: (LiveRoom) -> Void

    @ObservedObject private var library = LibraryStore.shared
    @State private var isEditing = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 400, maximum: 420), spacing: 40)
    ]

    private var onlineFavorites: [FavoriteRoomItem] {
        library.favorites.filter { $0.room.isLive }
    }

    private var offlineFavorites: [FavoriteRoomItem] {
        library.favorites.filter { !$0.room.isLive }
    }

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    // 顶部栏
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("我的收藏")
                                .font(.largeTitle.bold())
                                .foregroundColor(.white)
                            Text("正在直播 \(onlineFavorites.count) 位 · 共关注 \(library.favorites.count) 位 · \(library.lastSyncMessage)")
                                .font(.callout)
                                .foregroundColor(.white.opacity(0.62))
                        }

                        Spacer()

                        Button {
                            Task { await library.refreshFavoriteStatuses(using: .shared) }
                        } label: {
                            if library.isRefreshingFavorites {
                                ProgressView()
                            } else {
                                Label("刷新状态", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(library.isRefreshingFavorites || library.favorites.isEmpty)

                        Button {
                            library.triggerManualICloudSync()
                        } label: {
                            Label("iCloud 同步", systemImage: "icloud.and.arrow.up")
                        }

                        if !library.favorites.isEmpty {
                            Button {
                                isEditing.toggle()
                            } label: {
                                Label(isEditing ? "完成管理" : "管理收藏", systemImage: isEditing ? "checkmark" : "slider.horizontal.3")
                            }
                        }
                    }
                    .padding(.horizontal, 64)
                    .padding(.top, 24)

                    if library.favorites.isEmpty {
                        VStack(spacing: 20) {
                            Image(systemName: "heart.circle")
                                .font(.system(size: 72))
                                .foregroundColor(.white.opacity(0.35))
                            Text("还没有收藏的主播")
                                .font(.title3.bold())
                                .foregroundColor(.white)
                            Text("在播放直播时打开控制栏点击「收藏」，即可在这里实时追踪开播状态")
                                .font(.callout)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 150)
                    } else {
                        // 分组 1：正在直播
                        if !onlineFavorites.isEmpty {
                            sectionHeader(title: "正在直播", count: onlineFavorites.count, isLive: true)
                            favoriteGrid(onlineFavorites)
                        }

                        // 分组 2：未开播
                        if !offlineFavorites.isEmpty {
                            sectionHeader(title: "暂未开播", count: offlineFavorites.count, isLive: false)
                            favoriteGrid(offlineFavorites)
                                .opacity(0.75)
                        }
                    }
                }
                .padding(.bottom, 60)
            }
        }
        .task {
            if !library.favorites.isEmpty {
                await library.refreshFavoriteStatuses(using: .shared)
            }
        }
    }

    private func sectionHeader(title: String, count: Int, isLive: Bool) -> some View {
        HStack(spacing: 12) {
            LiveStatusDot(isLive: isLive)
            Text("\(title) (\(count))")
                .font(.title3.bold())
                .foregroundColor(.white)
        }
        .padding(.horizontal, 64)
    }

    private func favoriteGrid(_ items: [FavoriteRoomItem]) -> some View {
        LazyVGrid(columns: gridColumns, spacing: 44) {
            ForEach(items) { item in
                VStack(spacing: 14) {
                    LiveRoomCard(room: item.room) {
                        onOpenRoom(item.room)
                    }
                    if isEditing {
                        Button(role: .destructive) {
                            library.removeFavorite(id: item.id)
                        } label: {
                            Label("取消关注", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 64)
    }
}

/// Angel Live 风格观看历史独立页
struct HistoryView: View {
    let onOpenRoom: (LiveRoom) -> Void

    @ObservedObject private var library = LibraryStore.shared

    private let gridColumns = [
        GridItem(.adaptive(minimum: 400, maximum: 420), spacing: 40)
    ]

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("观看历史")
                                .font(.largeTitle.bold())
                                .foregroundColor(.white)
                            Text("最近观看的 \(library.history.count) 个直播间")
                                .font(.callout)
                                .foregroundColor(.white.opacity(0.6))
                        }

                        Spacer()

                        if !library.history.isEmpty {
                            Button(role: .destructive) {
                                library.clearHistory()
                            } label: {
                                Label("清空历史记录", systemImage: "trash")
                            }
                        }
                    }
                    .padding(.horizontal, 64)
                    .padding(.top, 24)

                    if library.history.isEmpty {
                        VStack(spacing: 18) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 72))
                                .foregroundColor(.white.opacity(0.35))
                            Text("暂无观看历史")
                                .font(.title3.bold())
                                .foregroundColor(.white)
                            Text("观看过的直播会自动记录在这里，方便一键回看")
                                .font(.callout)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 150)
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: 44) {
                            ForEach(library.history) { item in
                                LiveRoomCard(
                                    room: item.room,
                                    subtitleOverride: formatRelativeTime(item.watchedAt)
                                ) {
                                    onOpenRoom(item.room)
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

    private func formatRelativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
