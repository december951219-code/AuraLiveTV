import Foundation
import SwiftUI

/// 支持的直播平台
enum LivePlatform: String, CaseIterable, Codable, Identifiable, Hashable {
    case bilibili = "bilibili"
    case huya = "huya"
    case douyu = "douyu"
    case douyin = "douyin"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bilibili: return "哔哩哔哩"
        case .huya: return "虎牙直播"
        case .douyu: return "斗鱼直播"
        case .douyin: return "抖音直播"
        }
    }

    var shortName: String {
        switch self {
        case .bilibili: return "B站"
        case .huya: return "虎牙"
        case .douyu: return "斗鱼"
        case .douyin: return "抖音"
        }
    }

    var accentColor: Color {
        switch self {
        case .bilibili: return Color(red: 0.98, green: 0.45, blue: 0.60)
        case .huya: return Color(red: 1.00, green: 0.63, blue: 0.08)
        case .douyu: return Color(red: 1.00, green: 0.36, blue: 0.14)
        case .douyin: return Color(red: 0.16, green: 0.85, blue: 0.82)
        }
    }

    var systemImage: String {
        switch self {
        case .bilibili: return "tv.inset.filled"
        case .huya: return "flame.fill"
        case .douyu: return "fish.fill"
        case .douyin: return "music.note.tv.fill"
        }
    }
}

/// 直播间卡片与详情统一模型
struct LiveRoom: Identifiable, Codable, Hashable {
    let platform: LivePlatform
    let roomId: String
    var title: String
    var streamerName: String
    var avatarURL: String
    var coverURL: String
    var viewerCount: Int
    var areaName: String
    var isLive: Bool

    var id: String { "\(platform.rawValue)_\(roomId)" }

    var formattedViewerCount: String {
        if viewerCount >= 10_000 {
            let value = Double(viewerCount) / 10_000.0
            return String(format: "%.1f万", value)
        }
        return "\(viewerCount)"
    }
}

/// 直播分类 / 分区
struct LiveCategory: Identifiable, Codable, Hashable {
    let id: String
    let platform: LivePlatform
    let name: String
    var parentId: String?
    var iconURL: String?
    var subCategories: [LiveCategory]

    init(
        id: String,
        platform: LivePlatform,
        name: String,
        parentId: String? = nil,
        iconURL: String? = nil,
        subCategories: [LiveCategory] = []
    ) {
        self.id = id
        self.platform = platform
        self.name = name
        self.parentId = parentId
        self.iconURL = iconURL
        self.subCategories = subCategories
    }
}

/// 单个播放线路（不同 CDN 或主备节点）
struct LiveStreamLine: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let url: URL
    let headers: [String: String]
    let format: StreamFormat

    enum StreamFormat: String, Codable, Hashable {
        case hls
        case flv
        case unknown
    }
}

/// 单个清晰度档位（内部可包含多条播放线路）
struct LiveStreamQuality: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let sortPriority: Int
    let lines: [LiveStreamLine]
}

/// 解析后的完整直播播放信息
struct LivePlayInfo: Hashable {
    let room: LiveRoom
    let qualities: [LiveStreamQuality]
    let danmakuRoomId: String
    let danmakuToken: String?
    let danmakuHosts: [String]
}

/// 实时弹幕消息
struct DanmakuMessage: Identifiable, Hashable {
    let id = UUID()
    let sender: String
    let content: String
    let colorHex: UInt32
    let timestamp: Date

    init(sender: String = "", content: String, colorHex: UInt32 = 0xFFFFFF, timestamp: Date = Date()) {
        self.sender = sender
        self.content = content
        self.colorHex = colorHex
        self.timestamp = timestamp
    }

    var color: Color {
        let r = Double((colorHex >> 16) & 0xFF) / 255.0
        let g = Double((colorHex >> 8) & 0xFF) / 255.0
        let b = Double(colorHex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

/// 观看历史条目
struct WatchHistoryItem: Identifiable, Codable, Hashable {
    let room: LiveRoom
    var watchedAt: Date

    var id: String { room.id }
}

/// 收藏夹条目
struct FavoriteRoomItem: Identifiable, Codable, Hashable {
    var room: LiveRoom
    let addedAt: Date

    var id: String { room.id }
}
