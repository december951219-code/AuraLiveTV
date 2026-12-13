import Foundation

/// 哔哩哔哩直播平台服务
final class BilibiliService: LivePlatformService {
    let platform: LivePlatform = .bilibili
    private let http = HTTPClient.shared
    private var cachedBuvid3: String?

    private func buildHeaders() async -> [String: String] {
        var headers: [String: String] = [
            "Referer": "https://live.bilibili.com/",
            "Origin": "https://live.bilibili.com",
            "User-Agent": HTTPClient.defaultUserAgent
        ]
        let customCookie = await MainActor.run { AppSettingsStore.shared.bilibiliCookie.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !customCookie.isEmpty {
            headers["Cookie"] = customCookie
        } else {
            let buvid = await ensureBuvid3()
            headers["Cookie"] = "buvid3=\(buvid);"
        }
        return headers
    }

    private func ensureBuvid3() async -> String {
        if let cached = cachedBuvid3, !cached.isEmpty {
            return cached
        }
        do {
            let json = try await http.getJSON(urlString: "https://api.bilibili.com/x/frontend/finger/spi")
            if let data = json.dictValue("data") {
                let b3 = data.stringValue("b_3")
                if !b3.isEmpty {
                    cachedBuvid3 = b3
                    return b3
                }
            }
        } catch {}
        let fallback = "\(UUID().uuidString)infoc"
        cachedBuvid3 = fallback
        return fallback
    }

    func fetchRecommendedRooms(page: Int) async throws -> [LiveRoom] {
        let headers = await buildHeaders()
        let json = try await http.getJSON(
            urlString: "https://api.live.bilibili.com/xlive/web-interface/v1/second/getListByArea",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "platform", value: "web"),
                URLQueryItem(name: "sort", value: "online"),
                URLQueryItem(name: "page_size", value: "30"),
                URLQueryItem(name: "page", value: "\(page)")
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("B站推荐列表为空")
        }
        return data.arrayValue("list").compactMap { parseRoomCard($0) }
    }

    func fetchCategories() async throws -> [LiveCategory] {
        let headers = await buildHeaders()
        let json = try await http.getJSON(
            urlString: "https://api.live.bilibili.com/xlive/web-interface/v1/index/getWebAreaList",
            headers: headers,
            queryItems: [URLQueryItem(name: "source_id", value: "2")]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("B站分区列表解析失败")
        }
        let parents = data.arrayValue("data")
        return parents.map { parent in
            let parentId = parent.stringValue("id")
            let parentName = parent.stringValue("name")
            let subs = parent.arrayValue("list").map { item in
                LiveCategory(
                    id: item.stringValue("id"),
                    platform: .bilibili,
                    name: item.stringValue("name"),
                    parentId: parentId,
                    iconURL: item.stringValue("pic").normalizedURLString
                )
            }
            return LiveCategory(
                id: parentId,
                platform: .bilibili,
                name: parentName,
                subCategories: subs
            )
        }
    }

    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom] {
        let headers = await buildHeaders()
        let parentId = category.parentId ?? category.id
        let areaId = category.parentId == nil ? "0" : category.id
        let json = try await http.getJSON(
            urlString: "https://api.live.bilibili.com/xlive/web-interface/v1/second/getList",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "platform", value: "web"),
                URLQueryItem(name: "parent_area_id", value: parentId),
                URLQueryItem(name: "area_id", value: areaId),
                URLQueryItem(name: "sort_type", value: "online"),
                URLQueryItem(name: "page", value: "\(page)")
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("B站分区房间解析失败")
        }
        return data.arrayValue("list").compactMap { parseRoomCard($0) }
    }

    func searchRooms(keyword: String, page: Int) async throws -> [LiveRoom] {
        let headers = await buildHeaders()
        let json = try await http.getJSON(
            urlString: "https://api.bilibili.com/x/web-interface/search/type",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "search_type", value: "live_room"),
                URLQueryItem(name: "keyword", value: keyword),
                URLQueryItem(name: "page", value: "\(page)"),
                URLQueryItem(name: "order", value: "online")
            ]
        )
        guard let data = json.dictValue("data") else { return [] }
        let results = data.arrayValue("result")
        return results.compactMap { item in
            let roomId = item.stringValue("roomid")
            guard !roomId.isEmpty else { return nil }
            let rawTitle = item.stringValue("title")
                .replacingOccurrences(of: "<em class=\"keyword\">", with: "")
                .replacingOccurrences(of: "</em>", with: "")
            return LiveRoom(
                platform: .bilibili,
                roomId: roomId,
                title: rawTitle,
                streamerName: item.stringValue("uname"),
                avatarURL: item.stringValue("uface").normalizedURLString,
                coverURL: item.stringValue("user_cover").normalizedURLString,
                viewerCount: item.intValue("online"),
                areaName: item.stringValue("cate_name"),
                isLive: item.intValue("live_status") == 1
            )
        }
    }

    func fetchRoomDetail(roomId: String) async throws -> LiveRoom {
        let headers = await buildHeaders()
        let json = try await http.getJSON(
            urlString: "https://api.live.bilibili.com/room/v1/Room/get_info",
            headers: headers,
            queryItems: [URLQueryItem(name: "room_id", value: roomId)]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("无法获取B站房间详情")
        }
        let realRoomId = data.stringValue("room_id", default: roomId)
        let uid = data.stringValue("uid")
        var uname = "UP主"
        var face = ""

        if !uid.isEmpty,
           let masterJSON = try? await http.getJSON(
               urlString: "https://api.live.bilibili.com/live_user/v1/Master/info",
               headers: headers,
               queryItems: [URLQueryItem(name: "uid", value: uid)]
           ),
           let info = masterJSON.dictValue("data")?.dictValue("info") {
            uname = info.stringValue("uname", default: uname)
            face = info.stringValue("face").normalizedURLString
        }

        let cover = data.stringValue("user_cover").isEmpty
            ? data.stringValue("keyframe").normalizedURLString
            : data.stringValue("user_cover").normalizedURLString

        return LiveRoom(
            platform: .bilibili,
            roomId: realRoomId,
            title: data.stringValue("title"),
            streamerName: uname,
            avatarURL: face,
            coverURL: cover,
            viewerCount: data.intValue("online"),
            areaName: data.stringValue("area_name"),
            isLive: data.intValue("live_status") == 1
        )
    }

    func fetchPlayInfo(room: LiveRoom) async throws -> LivePlayInfo {
        let headers = await buildHeaders()
        let latestRoom = (try? await fetchRoomDetail(roomId: room.roomId)) ?? room
        let realRoomId = latestRoom.roomId

        // 首次查询获取全部可用画质列表与默认播放地址
        let initialData = try await requestPlayInfoData(roomId: realRoomId, qn: 10000, headers: headers)
        if initialData.intValue("live_status") != 1 {
            throw LiveServiceError.roomOffline
        }

        guard let playurl = initialData.dictValue("playurl_info")?.dictValue("playurl") else {
            throw LiveServiceError.noPlayableStream("B站未返回播放流信息")
        }

        // 解析清晰度描述映射
        var qnDescMap: [Int: String] = [:]
        for item in playurl.arrayValue("g_qn_desc") {
            let qn = item.intValue("qn")
            let desc = item.stringValue("desc")
            if qn > 0 && !desc.isEmpty {
                qnDescMap[qn] = desc
            }
        }

        // 获取该流支持的所有清晰度 qn
        let acceptQns = extractAcceptQns(from: playurl)
        let targetQns = acceptQns.isEmpty ? [10000] : acceptQns

        // 并发获取每个清晰度的多线路地址（优先 HLS 适配 Apple TV 原生硬件解码）
        var qualities: [LiveStreamQuality] = []
        let initialLines = extractLines(from: playurl, headers: headers)

        await withTaskGroup(of: LiveStreamQuality?.self) { group in
            for qn in targetQns {
                group.addTask { [weak self] in
                    guard let self else { return nil }
                    let lines: [LiveStreamLine]
                    if qn == targetQns.first && !initialLines.isEmpty {
                        lines = initialLines
                    } else if let qData = try? await self.requestPlayInfoData(roomId: realRoomId, qn: qn, headers: headers),
                              let qPlayurl = qData.dictValue("playurl_info")?.dictValue("playurl") {
                        lines = self.extractLines(from: qPlayurl, headers: headers)
                    } else {
                        lines = []
                    }
                    guard !lines.isEmpty else { return nil }
                    let name = qnDescMap[qn] ?? self.fallbackQnName(qn)
                    return LiveStreamQuality(
                        id: "bili_qn_\(qn)",
                        name: name,
                        sortPriority: qn,
                        lines: lines
                    )
                }
            }

            for await quality in group {
                if let q = quality {
                    qualities.append(q)
                }
            }
        }

        qualities.sort { $0.sortPriority > $1.sortPriority }
        guard !qualities.isEmpty else {
            throw LiveServiceError.noPlayableStream("B站未能解析出兼容 Apple TV 的 HLS 播放地址")
        }

        // 获取实时弹幕服务器与 Token
        let (danmakuToken, danmakuHosts) = await fetchDanmakuInfo(roomId: realRoomId, headers: headers)

        return LivePlayInfo(
            room: latestRoom,
            qualities: qualities,
            danmakuRoomId: realRoomId,
            danmakuToken: danmakuToken,
            danmakuHosts: danmakuHosts
        )
    }

    // MARK: - 私有解析辅助

    private func requestPlayInfoData(roomId: String, qn: Int, headers: [String: String]) async throws -> [String: Any] {
        let json = try await http.getJSON(
            urlString: "https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo",
            headers: headers,
            queryItems: [
                URLQueryItem(name: "room_id", value: roomId),
                URLQueryItem(name: "protocol", value: "0,1"),
                URLQueryItem(name: "format", value: "0,1,2"),
                URLQueryItem(name: "codec", value: "0,1"),
                URLQueryItem(name: "qn", value: "\(qn)"),
                URLQueryItem(name: "platform", value: "h5"),
                URLQueryItem(name: "ptype", value: "8"),
                URLQueryItem(name: "dolby", value: "5"),
                URLQueryItem(name: "panorama", value: "1")
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("B站播放接口返回异常")
        }
        return data
    }

    private func extractAcceptQns(from playurl: [String: Any]) -> [Int] {
        var set = Set<Int>()
        for stream in playurl.arrayValue("stream") {
            for format in stream.arrayValue("format") {
                for codec in format.arrayValue("codec") {
                    if let qns = codec["accept_qn"] as? [Int] {
                        qns.forEach { set.insert($0) }
                    } else if let nums = codec["accept_qn"] as? [NSNumber] {
                        nums.forEach { set.insert($0.intValue) }
                    }
                }
            }
        }
        return Array(set).sorted(by: >)
    }

    private func extractLines(from playurl: [String: Any], headers: [String: String]) -> [LiveStreamLine] {
        var hlsLines: [LiveStreamLine] = []
        var fallbackLines: [LiveStreamLine] = []

        let playbackHeaders = [
            "User-Agent": HTTPClient.defaultUserAgent,
            "Referer": "https://live.bilibili.com/"
        ]

        for stream in playurl.arrayValue("stream") {
            let protocolName = stream.stringValue("protocol_name")
            for format in stream.arrayValue("format") {
                let formatName = format.stringValue("format_name")
                for codec in format.arrayValue("codec") {
                    let codecName = codec.stringValue("codec_name")
                    let baseURL = codec.stringValue("base_url")
                    let urlInfos = codec.arrayValue("url_info")

                    for (index, info) in urlInfos.enumerated() {
                        let host = info.stringValue("host")
                        let extra = info.stringValue("extra")
                        let fullString = "\(host)\(baseURL)\(extra)"
                        guard let url = URL(string: fullString) else { continue }

                        let labelPrefix = index == 0 ? "主线" : "备线 \(index)"
                        let formatTag = formatName == "fmp4" ? "HLS-fMP4" : (formatName == "ts" ? "HLS-TS" : formatName.uppercased())
                        let codecTag = codecName == "hevc" ? "HEVC" : "AVC"
                        let lineName = "\(labelPrefix) (\(formatTag)·\(codecTag))"

                        let line = LiveStreamLine(
                            id: "\(protocolName)_\(formatName)_\(codecName)_\(index)",
                            name: lineName,
                            url: url,
                            headers: playbackHeaders,
                            format: protocolName == "http_hls" ? .hls : .flv
                        )

                        if protocolName == "http_hls" {
                            // 优先 ts 与 avc/hevc 兼容 Apple TV AVPlayer
                            hlsLines.append(line)
                        } else {
                            fallbackLines.append(line)
                        }
                    }
                }
            }
        }

        // 将 HLS-TS 和 fMP4 排序（ts 兼容性最好，排在前面）
        let sortedHLS = hlsLines.sorted { lhs, rhs in
            let lScore = lhs.name.contains("HLS-TS") ? 2 : 1
            let rScore = rhs.name.contains("HLS-TS") ? 2 : 1
            return lScore > rScore
        }
        return sortedHLS.isEmpty ? fallbackLines : sortedHLS
    }

    private func fetchDanmakuInfo(roomId: String, headers: [String: String]) async -> (String?, [String]) {
        do {
            let json = try await http.getJSON(
                urlString: "https://api.live.bilibili.com/xlive/web-room/v1/index/getDanmuInfo",
                headers: headers,
                queryItems: [
                    URLQueryItem(name: "id", value: roomId),
                    URLQueryItem(name: "type", value: "0")
                ]
            )
            if let data = json.dictValue("data") {
                let token = data.stringValue("token")
                let hosts = data.arrayValue("host_list").compactMap { item -> String? in
                    let host = item.stringValue("host")
                    let port = item.intValue("wss_port", default: 443)
                    return host.isEmpty ? nil : "wss://\(host):\(port)/sub"
                }
                return (token.isEmpty ? nil : token, hosts.isEmpty ? ["wss://broadcastlv.chat.bilibili.com:443/sub"] : hosts)
            }
        } catch {}
        return (nil, ["wss://broadcastlv.chat.bilibili.com:443/sub"])
    }

    private func parseRoomCard(_ dict: [String: Any]) -> LiveRoom? {
        let roomId = dict.stringValue("roomid")
        guard !roomId.isEmpty else { return nil }
        let cover = dict.stringValue("cover").isEmpty
            ? dict.stringValue("user_cover").normalizedURLString
            : dict.stringValue("cover").normalizedURLString
        return LiveRoom(
            platform: .bilibili,
            roomId: roomId,
            title: dict.stringValue("title"),
            streamerName: dict.stringValue("uname"),
            avatarURL: dict.stringValue("face").normalizedURLString,
            coverURL: cover,
            viewerCount: dict.intValue("online"),
            areaName: dict.stringValue("area_name"),
            isLive: true
        )
    }

    private func fallbackQnName(_ qn: Int) -> String {
        switch qn {
        case 30000: return "杜比"
        case 20000: return "4K"
        case 10000: return "原画"
        case 400: return "蓝光"
        case 250: return "超清"
        case 150: return "高清"
        default: return "流畅"
        }
    }
}
