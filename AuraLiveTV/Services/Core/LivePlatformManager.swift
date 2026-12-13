import Foundation

/// 聚合平台调度中心
final class LivePlatformManager {
    static let shared = LivePlatformManager()

    private let services: [LivePlatform: LivePlatformService]

    private init() {
        self.services = [
            .bilibili: BilibiliService(),
            .huya: HuyaService(),
            .douyu: DouyuService(),
            .douyin: DouyinService()
        ]
    }

    func service(for platform: LivePlatform) -> LivePlatformService {
        services[platform]!
    }

    /// 首页多平台聚合推荐（并发拉取四个平台并交错展示）
    func fetchAggregatedRecommendations(page: Int = 1) async -> [LiveRoom] {
        var bucket: [LivePlatform: [LiveRoom]] = [:]

        await withTaskGroup(of: (LivePlatform, [LiveRoom]).self) { group in
            for platform in LivePlatform.allCases {
                group.addTask { [weak self] in
                    guard let service = self?.services[platform] else { return (platform, []) }
                    let rooms = (try? await service.fetchRecommendedRooms(page: page)) ?? []
                    return (platform, rooms)
                }
            }
            for await (platform, rooms) in group {
                bucket[platform] = rooms
            }
        }

        // 交错合并，使首页同时呈现四个平台的热门直播
        var merged: [LiveRoom] = []
        let maxCount = bucket.values.map(\.count).max() ?? 0
        for idx in 0..<maxCount {
            for platform in LivePlatform.allCases {
                if let list = bucket[platform], idx < list.count {
                    merged.append(list[idx])
                }
            }
        }
        return merged
    }

    /// 全平台并发搜索
    func searchAllPlatforms(keyword: String, selectedPlatform: LivePlatform? = nil, page: Int = 1) async -> [LiveRoom] {
        let targets = selectedPlatform.map { [$0] } ?? LivePlatform.allCases
        var allRooms: [LiveRoom] = []

        await withTaskGroup(of: [LiveRoom].self) { group in
            for platform in targets {
                group.addTask { [weak self] in
                    guard let service = self?.services[platform] else { return [] }
                    return (try? await service.searchRooms(keyword: keyword, page: page)) ?? []
                }
            }
            for await rooms in group {
                allRooms.append(contentsOf: rooms)
            }
        }

        return allRooms.sorted { lhs, rhs in
            if lhs.isLive != rhs.isLive { return lhs.isLive && !rhs.isLive }
            return lhs.viewerCount > rhs.viewerCount
        }
    }

    func fetchCategories(for platform: LivePlatform) async throws -> [LiveCategory] {
        try await service(for: platform).fetchCategories()
    }

    func fetchRecommendedRooms(for platform: LivePlatform, page: Int) async throws -> [LiveRoom] {
        try await service(for: platform).fetchRecommendedRooms(page: page)
    }

    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom] {
        try await service(for: category.platform).fetchCategoryRooms(category: category, page: page)
    }

    func fetchRoomDetail(platform: LivePlatform, roomId: String) async throws -> LiveRoom {
        try await service(for: platform).fetchRoomDetail(roomId: roomId)
    }

    func fetchPlayInfo(for room: LiveRoom) async throws -> LivePlayInfo {
        try await service(for: room.platform).fetchPlayInfo(room: room)
    }
}
