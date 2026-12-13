import Foundation

/// 抖音直播平台服务
final class DouyinService: LivePlatformService {
    let platform: LivePlatform = .douyin
    private let http = HTTPClient.shared
    private var cachedTtwid: String?

    private func buildHeaders() async -> [String: String] {
        let customCookie = await MainActor.run {
            AppSettingsStore.shared.douyinCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let cookie: String
        if !customCookie.isEmpty {
            cookie = customCookie
        } else {
            let ttwid = await ensureTtwid()
            cookie = "ttwid=\(ttwid); __ac_nonce=065432100000000000000;"
        }
        return [
            "User-Agent": HTTPClient.defaultUserAgent,
            "Referer": "https://live.douyin.com/",
            "Origin": "https://live.douyin.com",
            "Cookie": cookie
        ]
    }

    private func ensureTtwid() async -> String {
        if let cached = cachedTtwid, !cached.isEmpty {
            return cached
        }
        do {
            let (_, response) = try await http.getData(
                urlString: "https://live.douyin.com/",
                headers: ["User-Agent": HTTPClient.defaultUserAgent]
            )
            if let setCookie = response.value(forHTTPHeaderField: "Set-Cookie"),
               let range = setCookie.range(of: #"ttwid=([^;]+)"#, options: .regularExpression) {
                let token = String(setCookie[range]).replacingOccurrences(of: "ttwid=", with: "")
                if !token.isEmpty {
                    cachedTtwid = token
                    return token
                }
            }
        } catch {}
        return "1%7CDefaultAuraLiveTtwidToken"
    }

    func fetchRecommendedRooms(page: Int) async throws -> [LiveRoom] {
        let defaultCat = LiveCategory(id: "720", platform: .douyin, name: "热门", parentId: "4")
        return try await fetchCategoryRooms(category: defaultCat, page: page)
    }

    func fetchCategories() async throws -> [LiveCategory] {
        // 抖音热门直播分区预设（支持直接拉取分区列表）
        return [
            LiveCategory(id: "hot", platform: .douyin, name: "热门精选", subCategories: [
                LiveCategory(id: "720", platform: .douyin, name: "热门推荐", parentId: "4"),
                LiveCategory(id: "1", platform: .douyin, name: "游戏", parentId: "4"),
                LiveCategory(id: "2", platform: .douyin, name: "娱乐", parentId: "4"),
                LiveCategory(id: "3", platform: .douyin, name: "知识", parentId: "4"),
                LiveCategory(id: "4", platform: .douyin, name: "户外", parentId: "4")
            ]),
            LiveCategory(id: "game", platform: .douyin, name: "热门游戏", subCategories: [
                LiveCategory(id: "1020000", platform: .douyin, name: "王者荣耀", parentId: "2"),
                LiveCategory(id: "1010000", platform: .douyin, name: "英雄联盟", parentId: "2"),
                LiveCategory(id: "1030000", platform: .douyin, name: "和平精英", parentId: "2"),
                LiveCategory(id: "1050000", platform: .douyin, name: "无畏契约", parentId: "2"),
                LiveCategory(id: "1080000", platform: .douyin, name: "主机单机", parentId: "2")
            ])
        ]
    }

    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom] {
        let headers = await buildHeaders()
        let offset = max(0, (page - 1) * 15)
        let partitionType = category.parentId ?? "4"

        let json = try await http.getJSON(
            urlString: "https://live.douyin.com/webcast/web/partition/detail/room/v2/",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "aid", value: "6383"),
                URLQueryItem(name: "app_name", value: "douyin_web"),
                URLQueryItem(name: "live_id", value: "1"),
                URLQueryItem(name: "device_platform", value: "web"),
                URLQueryItem(name: "count", value: "15"),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "partition", value: category.id),
                URLQueryItem(name: "partition_type", value: partitionType),
                URLQueryItem(name: "req_from", value: "2")
            ]
        )

        guard let list = json.dictValue("data")?.arrayValue("data") else {
            return []
        }

        return list.compactMap { wrapper in
            let webRid = wrapper.stringValue("web_rid")
            guard let room = wrapper.dictValue("room"), !webRid.isEmpty else { return nil }
            let owner = room.dictValue("owner") ?? [:]
            let cover = (room.dictValue("cover")?["url_list"] as? [String])?.first ?? ""
            let avatar = (owner.dictValue("avatar_thumb")?["url_list"] as? [String])?.first ?? ""
            let viewers = room.dictValue("room_view_stats")?.intValue("display_value")
                ?? room.intValue("user_count")

            return LiveRoom(
                platform: .douyin,
                roomId: webRid,
                title: room.stringValue("title"),
                streamerName: owner.stringValue("nickname", default: "抖音主播"),
                avatarURL: avatar.normalizedURLString,
                coverURL: cover.normalizedURLString,
                viewerCount: viewers,
                areaName: category.name,
                isLive: room.intValue("status") == 2
            )
        }
    }

    func searchRooms(keyword: String, page: Int) async throws -> [LiveRoom] {
        // 如果用户输入的是纯数字房间号（web_rid），可直接精确查询该直播间
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.allSatisfy(\.isNumber), trimmed.count >= 5 {
            if let direct = try? await fetchRoomDetail(roomId: trimmed) {
                return [direct]
            }
        }

        let headers = await buildHeaders()
        let offset = max(0, (page - 1) * 15)
        let json = try await http.getJSON(
            urlString: "https://www.douyin.com/aweme/v1/web/live/search/",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "device_platform", value: "webapp"),
                URLQueryItem(name: "aid", value: "6383"),
                URLQueryItem(name: "channel", value: "channel_pc_web"),
                URLQueryItem(name: "search_channel", value: "aweme_live"),
                URLQueryItem(name: "keyword", value: trimmed),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "count", value: "15")
            ]
        )

        let items = json.arrayValue("data")
        return items.compactMap { entry in
            guard let lives = entry.dictValue("lives"),
                  let rawDataStr = lives["rawdata"] as? String,
                  let rawData = rawDataStr.data(using: .utf8),
                  let room = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
                return nil
            }
            let owner = room.dictValue("owner") ?? [:]
            let webRid = owner.stringValue("web_rid", default: room.stringValue("id_str"))
            guard !webRid.isEmpty else { return nil }
            let cover = (room.dictValue("cover")?["url_list"] as? [String])?.first ?? ""
            let avatar = (owner.dictValue("avatar_thumb")?["url_list"] as? [String])?.first ?? ""

            return LiveRoom(
                platform: .douyin,
                roomId: webRid,
                title: room.stringValue("title"),
                streamerName: owner.stringValue("nickname"),
                avatarURL: avatar.normalizedURLString,
                coverURL: cover.normalizedURLString,
                viewerCount: room.intValue("user_count"),
                areaName: "抖音直播",
                isLive: room.intValue("status") == 2
            )
        }
    }

    func fetchRoomDetail(roomId: String) async throws -> LiveRoom {
        let enterData = try await fetchRoomEnterData(webRid: roomId)
        guard let roomDict = enterData.arrayValue("data").first else {
            throw LiveServiceError.parseFailure("抖音房间信息为空")
        }
        let owner = enterData.dictValue("user") ?? roomDict.dictValue("owner") ?? [:]
        let cover = (roomDict.dictValue("cover")?["url_list"] as? [String])?.first ?? ""
        let avatar = (owner.dictValue("avatar_thumb")?["url_list"] as? [String])?.first ?? ""

        return LiveRoom(
            platform: .douyin,
            roomId: roomId,
            title: roomDict.stringValue("title"),
            streamerName: owner.stringValue("nickname", default: "抖音主播"),
            avatarURL: avatar.normalizedURLString,
            coverURL: cover.normalizedURLString,
            viewerCount: roomDict.intValue("user_count"),
            areaName: "抖音直播",
            isLive: roomDict.intValue("status") == 2
        )
    }

    func fetchPlayInfo(room: LiveRoom) async throws -> LivePlayInfo {
        let enterData = try await fetchRoomEnterData(webRid: room.roomId)
        guard let roomDict = enterData.arrayValue("data").first else {
            throw LiveServiceError.parseFailure("抖音直播间数据缺失（可在设置中填入抖音 Cookie 提升稳定性）")
        }

        let status = roomDict.intValue("status")
        guard status == 2 else {
            throw LiveServiceError.roomOffline
        }

        let owner = enterData.dictValue("user") ?? roomDict.dictValue("owner") ?? [:]
        let updatedRoom = LiveRoom(
            platform: .douyin,
            roomId: room.roomId,
            title: roomDict.stringValue("title", default: room.title),
            streamerName: owner.stringValue("nickname", default: room.streamerName),
            avatarURL: ((owner.dictValue("avatar_thumb")?["url_list"] as? [String])?.first ?? room.avatarURL).normalizedURLString,
            coverURL: ((roomDict.dictValue("cover")?["url_list"] as? [String])?.first ?? room.coverURL).normalizedURLString,
            viewerCount: roomDict.intValue("user_count", default: room.viewerCount),
            areaName: room.areaName,
            isLive: true
        )

        guard let streamURLDict = roomDict.dictValue("stream_url") else {
            throw LiveServiceError.noPlayableStream("抖音未返回播放流字段")
        }

        let playbackHeaders = [
            "User-Agent": HTTPClient.defaultUserAgent,
            "Referer": "https://live.douyin.com/"
        ]

        var qualityLinesMap: [String: [LiveStreamLine]] = [:]

        // 1. 解析 hls_pull_url_map（标准 HLS 多画质）
        if let hlsMap = streamURLDict["hls_pull_url_map"] as? [String: String] {
            for (key, urlStr) in hlsMap {
                guard let url = URL(string: urlStr.normalizedURLString) else { continue }
                let line = LiveStreamLine(
                    id: "douyin_hls_main_\(key)",
                    name: "主线路 (HLS)",
                    url: url,
                    headers: playbackHeaders,
                    format: .hls
                )
                qualityLinesMap[key, default: []].append(line)
            }
        }

        // 2. 解析 live_core_sdk_data 中的多线路备用节点
        if let sdkStr = streamURLDict.dictValue("live_core_sdk_data")?.dictValue("pull_data")?.stringValue("stream_data"),
           let sdkData = sdkStr.data(using: .utf8),
           let sdkJSON = try? JSONSerialization.jsonObject(with: sdkData) as? [String: Any],
           let dataMap = sdkJSON.dictValue("data") {
            let keyMap: [(sdkKey: String, stdKey: String)] = [
                ("origin", "ORIGIN"),
                ("uhd", "FULL_HD1"),
                ("hd", "HD1"),
                ("sd", "SD2"),
                ("ld", "SD1")
            ]
            for (sdkKey, stdKey) in keyMap {
                guard let main = dataMap.dictValue(sdkKey)?.dictValue("main") else { continue }
                let hlsStr = main.stringValue("hls")
                if let url = URL(string: hlsStr.normalizedURLString), !hlsStr.isEmpty {
                    let alreadyExists = qualityLinesMap[stdKey]?.contains(where: { $0.url == url }) ?? false
                    if !alreadyExists {
                        qualityLinesMap[stdKey, default: []].append(
                            LiveStreamLine(
                                id: "douyin_sdk_hls_\(sdkKey)",
                                name: "备用线路 (HLS)",
                                url: url,
                                headers: playbackHeaders,
                                format: .hls
                            )
                        )
                    }
                }
            }
        }

        // 3. 兜底默认 hls_pull_url
        if qualityLinesMap.isEmpty,
           let defaultHLS = streamURLDict["hls_pull_url"] as? String,
           let url = URL(string: defaultHLS.normalizedURLString) {
            qualityLinesMap["ORIGIN"] = [
                LiveStreamLine(
                    id: "douyin_default_hls",
                    name: "默认线路 (HLS)",
                    url: url,
                    headers: playbackHeaders,
                    format: .hls
                )
            ]
        }

        let qualityOrder: [(key: String, title: String, priority: Int)] = [
            ("ORIGIN", "原画", 500),
            ("FULL_HD1", "蓝光 1080P", 400),
            ("HD1", "超清 720P", 300),
            ("SD2", "高清", 200),
            ("SD1", "标清", 100)
        ]

        var qualities: [LiveStreamQuality] = []
        for entry in qualityOrder {
            if let lines = qualityLinesMap[entry.key], !lines.isEmpty {
                qualities.append(
                    LiveStreamQuality(
                        id: "douyin_q_\(entry.key)",
                        name: entry.title,
                        sortPriority: entry.priority,
                        lines: lines
                    )
                )
            }
        }

        // 包含任何未在预设列表中的额外清晰度 key
        for (key, lines) in qualityLinesMap where !qualityOrder.contains(where: { $0.key == key }) && !lines.isEmpty {
            qualities.append(
                LiveStreamQuality(
                    id: "douyin_q_\(key)",
                    name: key,
                    sortPriority: 50,
                    lines: lines
                )
            )
        }

        qualities.sort { $0.sortPriority > $1.sortPriority }
        guard !qualities.isEmpty else {
            throw LiveServiceError.noPlayableStream("抖音未返回可用 HLS 清晰度流")
        }

        let realRoomId = roomDict.stringValue("id_str", default: room.roomId)
        return LivePlayInfo(
            room: updatedRoom,
            qualities: qualities,
            danmakuRoomId: realRoomId,
            danmakuToken: nil,
            danmakuHosts: []
        )
    }

    private func fetchRoomEnterData(webRid: String) async throws -> [String: Any] {
        let headers = await buildHeaders()
        let json = try await http.getJSON(
            urlString: "https://live.douyin.com/webcast/room/web/enter/",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "aid", value: "6383"),
                URLQueryItem(name: "app_name", value: "douyin_web"),
                URLQueryItem(name: "live_id", value: "1"),
                URLQueryItem(name: "device_platform", value: "web"),
                URLQueryItem(name: "enter_from", value: "web_live"),
                URLQueryItem(name: "web_rid", value: webRid)
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("抖音进入房间接口返回为空")
        }
        return data
    }
}
