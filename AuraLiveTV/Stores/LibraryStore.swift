import Foundation

/// 收藏夹与观看历史管理器（本地 UserDefaults + iCloud Key-Value Storage 双向同步）
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var favorites: [FavoriteRoomItem] = []
    @Published private(set) var history: [WatchHistoryItem] = []
    @Published var isRefreshingFavorites = false
    @Published var lastSyncMessage: String = "本地已同步"

    private let defaults = UserDefaults.standard
    private let cloudStore = NSUbiquitousKeyValueStore.default
    private let favoritesKey = "auralive.favorites.v1"
    private let historyKey = "auralive.history.v1"
    private let maxHistoryCount = 80

    private init() {
        loadFromLocal()
        observeCloudChanges()
        pullFromICloudIfAvailable()
    }

    // MARK: - 收藏操作

    func isFavorite(_ room: LiveRoom) -> Bool {
        favorites.contains(where: { $0.id == room.id })
    }

    func toggleFavorite(_ room: LiveRoom) {
        if let index = favorites.firstIndex(where: { $0.id == room.id }) {
            favorites.remove(at: index)
        } else {
            let item = FavoriteRoomItem(room: room, addedAt: Date())
            favorites.insert(item, at: 0)
        }
        persistFavorites()
    }

    func removeFavorite(id: String) {
        favorites.removeAll(where: { $0.id == id })
        persistFavorites()
    }

    /// 并发刷新所有收藏直播间的开播状态、标题和人气，并将正在直播的房间排在前面
    func refreshFavoriteStatuses(using manager: LivePlatformManager) async {
        guard !favorites.isEmpty else { return }
        isRefreshingFavorites = true
        defer { isRefreshingFavorites = false }

        let currentItems = favorites
        var updatedMap: [String: LiveRoom] = [:]

        await withTaskGroup(of: (String, LiveRoom?).self) { group in
            for item in currentItems {
                group.addTask {
                    do {
                        let detail = try await manager.fetchRoomDetail(
                            platform: item.room.platform,
                            roomId: item.room.roomId
                        )
                        return (item.id, detail)
                    } catch {
                        var offlineRoom = item.room
                        offlineRoom.isLive = false
                        return (item.id, offlineRoom)
                    }
                }
            }

            for await (id, updatedRoom) in group {
                if let room = updatedRoom {
                    updatedMap[id] = room
                }
            }
        }

        favorites = favorites.map { item in
            var copy = item
            if let fresh = updatedMap[item.id] {
                copy.room = fresh
            }
            return copy
        }
        .sorted { lhs, rhs in
            if lhs.room.isLive != rhs.room.isLive {
                return lhs.room.isLive && !rhs.room.isLive
            }
            if lhs.room.viewerCount != rhs.room.viewerCount {
                return lhs.room.viewerCount > rhs.room.viewerCount
            }
            return lhs.addedAt > rhs.addedAt
        }

        persistFavorites()
    }

    // MARK: - 观看历史操作

    func recordWatch(_ room: LiveRoom) {
        history.removeAll(where: { $0.id == room.id })
        history.insert(WatchHistoryItem(room: room, watchedAt: Date()), at: 0)
        if history.count > maxHistoryCount {
            history = Array(history.prefix(maxHistoryCount))
        }
        persistHistory()
    }

    func removeHistory(id: String) {
        history.removeAll(where: { $0.id == id })
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    // MARK: - iCloud & 本地持久化

    func triggerManualICloudSync() {
        guard AppSettingsStore.shared.iCloudSyncEnabled else {
            lastSyncMessage = "iCloud 同步已在设置中关闭"
            return
        }
        pushToICloud()
        let ok = cloudStore.synchronize()
        pullFromICloudIfAvailable()
        lastSyncMessage = ok ? "已同步至 iCloud（\(formattedNow())）" : "已保存到本地（未启用 iCloud 签名权限）"
    }

    private func loadFromLocal() {
        if let data = defaults.data(forKey: favoritesKey),
           let decoded = try? JSONDecoder().decode([FavoriteRoomItem].self, from: data) {
            self.favorites = decoded
        }
        if let data = defaults.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([WatchHistoryItem].self, from: data) {
            self.history = decoded
        }
    }

    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            defaults.set(data, forKey: favoritesKey)
            if AppSettingsStore.shared.iCloudSyncEnabled {
                cloudStore.set(data, forKey: favoritesKey)
                cloudStore.synchronize()
            }
        }
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: historyKey)
            if AppSettingsStore.shared.iCloudSyncEnabled {
                cloudStore.set(data, forKey: historyKey)
                cloudStore.synchronize()
            }
        }
    }

    private func pushToICloud() {
        if let favData = try? JSONEncoder().encode(favorites) {
            cloudStore.set(favData, forKey: favoritesKey)
        }
        if let histData = try? JSONEncoder().encode(history) {
            cloudStore.set(histData, forKey: historyKey)
        }
    }

    private func pullFromICloudIfAvailable() {
        guard AppSettingsStore.shared.iCloudSyncEnabled else { return }
        cloudStore.synchronize()

        if let data = cloudStore.data(forKey: favoritesKey),
           let cloudFavorites = try? JSONDecoder().decode([FavoriteRoomItem].self, from: data),
           !cloudFavorites.isEmpty {
            // 合并本地与云端收藏（按房间 ID 去重）
            var merged: [String: FavoriteRoomItem] = [:]
            for item in favorites { merged[item.id] = item }
            for item in cloudFavorites {
                if let existing = merged[item.id] {
                    merged[item.id] = item.addedAt > existing.addedAt ? item : existing
                } else {
                    merged[item.id] = item
                }
            }
            favorites = Array(merged.values).sorted(by: { $0.addedAt > $1.addedAt })
            if let encoded = try? JSONEncoder().encode(favorites) {
                defaults.set(encoded, forKey: favoritesKey)
            }
            lastSyncMessage = "已与 iCloud 合并收藏（\(formattedNow())）"
        }

        if let data = cloudStore.data(forKey: historyKey),
           let cloudHistory = try? JSONDecoder().decode([WatchHistoryItem].self, from: data),
           !cloudHistory.isEmpty {
            var merged: [String: WatchHistoryItem] = [:]
            for item in history { merged[item.id] = item }
            for item in cloudHistory {
                if let existing = merged[item.id] {
                    merged[item.id] = item.watchedAt > existing.watchedAt ? item : existing
                } else {
                    merged[item.id] = item
                }
            }
            history = Array(merged.values)
                .sorted(by: { $0.watchedAt > $1.watchedAt })
                .prefix(maxHistoryCount)
                .map { $0 }
            if let encoded = try? JSONEncoder().encode(history) {
                defaults.set(encoded, forKey: historyKey)
            }
        }
    }

    private func observeCloudChanges() {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloudStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.pullFromICloudIfAvailable()
            }
        }
    }

    private func formattedNow() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}
