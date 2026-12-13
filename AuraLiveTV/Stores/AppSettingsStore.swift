import Foundation
import SwiftUI

enum DanmakuDisplayArea: String, CaseIterable, Codable, Identifiable {
    case topQuarter = "topQuarter"
    case topHalf = "topHalf"
    case fullScreen = "fullScreen"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .topQuarter: return "顶部 1/4"
        case .topHalf: return "上半屏"
        case .fullScreen: return "全屏"
        }
    }

    var heightRatio: CGFloat {
        switch self {
        case .topQuarter: return 0.28
        case .topHalf: return 0.52
        case .fullScreen: return 0.88
        }
    }
}

enum DanmakuFontSize: String, CaseIterable, Codable, Identifiable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .small: return 26
        case .medium: return 34
        case .large: return 44
        }
    }
}

/// 应用全局设置（弹幕、清晰度偏好、iCloud 开关、平台 Cookie）
@MainActor
final class AppSettingsStore: ObservableObject {
    static let shared = AppSettingsStore()

    private let defaults = UserDefaults.standard

    @Published var danmakuEnabled: Bool {
        didSet { defaults.set(danmakuEnabled, forKey: Keys.danmakuEnabled) }
    }
    @Published var danmakuOpacity: Double {
        didSet { defaults.set(danmakuOpacity, forKey: Keys.danmakuOpacity) }
    }
    @Published var danmakuFontSize: DanmakuFontSize {
        didSet { defaults.set(danmakuFontSize.rawValue, forKey: Keys.danmakuFontSize) }
    }
    @Published var danmakuArea: DanmakuDisplayArea {
        didSet { defaults.set(danmakuArea.rawValue, forKey: Keys.danmakuArea) }
    }
    @Published var danmakuSpeed: Double {
        didSet { defaults.set(danmakuSpeed, forKey: Keys.danmakuSpeed) }
    }
    @Published var preferHighestQuality: Bool {
        didSet { defaults.set(preferHighestQuality, forKey: Keys.preferHighestQuality) }
    }
    @Published var iCloudSyncEnabled: Bool {
        didSet { defaults.set(iCloudSyncEnabled, forKey: Keys.iCloudSyncEnabled) }
    }
    @Published var bilibiliCookie: String {
        didSet { defaults.set(bilibiliCookie, forKey: Keys.bilibiliCookie) }
    }
    @Published var douyinCookie: String {
        didSet { defaults.set(douyinCookie, forKey: Keys.douyinCookie) }
    }

    private enum Keys {
        static let danmakuEnabled = "settings.danmakuEnabled"
        static let danmakuOpacity = "settings.danmakuOpacity"
        static let danmakuFontSize = "settings.danmakuFontSize"
        static let danmakuArea = "settings.danmakuArea"
        static let danmakuSpeed = "settings.danmakuSpeed"
        static let preferHighestQuality = "settings.preferHighestQuality"
        static let iCloudSyncEnabled = "settings.iCloudSyncEnabled"
        static let bilibiliCookie = "settings.bilibiliCookie"
        static let douyinCookie = "settings.douyinCookie"
    }

    private init() {
        self.danmakuEnabled = defaults.object(forKey: Keys.danmakuEnabled) as? Bool ?? true
        self.danmakuOpacity = defaults.object(forKey: Keys.danmakuOpacity) as? Double ?? 0.85
        let sizeRaw = defaults.string(forKey: Keys.danmakuFontSize) ?? DanmakuFontSize.medium.rawValue
        self.danmakuFontSize = DanmakuFontSize(rawValue: sizeRaw) ?? .medium
        let areaRaw = defaults.string(forKey: Keys.danmakuArea) ?? DanmakuDisplayArea.topHalf.rawValue
        self.danmakuArea = DanmakuDisplayArea(rawValue: areaRaw) ?? .topHalf
        self.danmakuSpeed = defaults.object(forKey: Keys.danmakuSpeed) as? Double ?? 1.0
        self.preferHighestQuality = defaults.object(forKey: Keys.preferHighestQuality) as? Bool ?? true
        self.iCloudSyncEnabled = defaults.object(forKey: Keys.iCloudSyncEnabled) as? Bool ?? true
        self.bilibiliCookie = defaults.string(forKey: Keys.bilibiliCookie) ?? ""
        self.douyinCookie = defaults.string(forKey: Keys.douyinCookie) ?? ""
    }
}
