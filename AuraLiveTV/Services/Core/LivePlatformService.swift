import Foundation

enum LiveServiceError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case roomOffline
    case parseFailure(String)
    case noPlayableStream(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "请求地址无效"
        case .networkFailure(let detail):
            return "网络请求失败：\(detail)"
        case .roomOffline:
            return "主播当前未开播"
        case .parseFailure(let detail):
            return "直播间数据解析失败：\(detail)"
        case .noPlayableStream(let detail):
            return "未获取到可用播放源：\(detail)"
        }
    }
}

/// 直播平台统一服务协议
protocol LivePlatformService {
    var platform: LivePlatform { get }

    /// 获取热门/推荐直播间
    func fetchRecommendedRooms(page: Int) async throws -> [LiveRoom]

    /// 获取分区分类列表
    func fetchCategories() async throws -> [LiveCategory]

    /// 获取某个分区下的直播间列表
    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom]

    /// 搜索直播间
    func searchRooms(keyword: String, page: Int) async throws -> [LiveRoom]

    /// 刷新单个房间最新信息（开播状态、标题、人气等）
    func fetchRoomDetail(roomId: String) async throws -> LiveRoom

    /// 解析房间播放流（返回多画质与多线路）
    func fetchPlayInfo(room: LiveRoom) async throws -> LivePlayInfo
}
