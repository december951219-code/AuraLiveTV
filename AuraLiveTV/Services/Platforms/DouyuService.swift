import Foundation
import CryptoKit
import JavaScriptCore

/// 斗鱼直播平台服务（使用系统原生 JavaScriptCore 执行动态签名以获取多画质与多 CDN 线路）
final class DouyuService: LivePlatformService {
    let platform: LivePlatform = .douyu
    private let http = HTTPClient.shared
    private let did = "10000000000000000000000000001501"

    private let defaultHeaders: [String: String] = [
        "Referer": "https://www.douyu.com/",
        "User-Agent": HTTPClient.defaultUserAgent
    ]

    func fetchRecommendedRooms(page: Int) async throws -> [LiveRoom] {
        let json = try await http.getJSON(
            urlString: "https://www.douyu.com/gapi/rkc/directory/mixList/0_0/\(page)",
            headers: defaultHeaders
        )
        guard let list = json.dictValue("data")?.arrayValue("rl") else {
            throw LiveServiceError.parseFailure("斗鱼推荐列表为空")
        }
        return list.compactMap { parseRoomCard($0) }
    }

    func fetchCategories() async throws -> [LiveCategory] {
        let json = try await http.getJSON(
            urlString: "https://m.douyu.com/api/cate/list",
            headers: ["User-Agent": HTTPClient.mobileUserAgent]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("斗鱼分类数据解析失败")
        }
        let cate1List = data.arrayValue("cate1Info")
        let cate2List = data.arrayValue("cate2Info")

        return cate1List.map { c1 in
            let id1 = c1.stringValue("cate1Id")
            let name1 = c1.stringValue("cate1Name")
            let subs = cate2List
                .filter { $0.stringValue("cate1Id") == id1 }
                .map { c2 in
                    LiveCategory(
                        id: c2.stringValue("cate2Id"),
                        platform: .douyu,
                        name: c2.stringValue("cate2Name"),
                        parentId: id1,
                        iconURL: c2.stringValue("icon").normalizedURLString
                    )
                }
            return LiveCategory(id: id1, platform: .douyu, name: name1, subCategories: subs)
        }
    }

    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom] {
        let path = category.parentId == nil ? "1_\(category.id)" : "2_\(category.id)"
        let json = try await http.getJSON(
            urlString: "https://www.douyu.com/gapi/rkc/directory/mixList/\(path)/\(page)",
            headers: defaultHeaders
        )
        guard let list = json.dictValue("data")?.arrayValue("rl") else { return [] }
        return list.compactMap { parseRoomCard($0) }
    }

    func searchRooms(keyword: String, page: Int) async throws -> [LiveRoom] {
        let json = try await http.getJSON(
            urlString: "https://www.douyu.com/japi/search/api/searchShow",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "kw", value: keyword),
                URLQueryItem(name: "page", value: "\(page)"),
                URLQueryItem(name: "pageSize", value: "20")
            ]
        )
        guard let list = json.dictValue("data")?.arrayValue("relateShow") else { return [] }
        return list.compactMap { item in
            let roomId = item.stringValue("rid")
            guard !roomId.isEmpty else { return nil }
            return LiveRoom(
                platform: .douyu,
                roomId: roomId,
                title: item.stringValue("roomName"),
                streamerName: item.stringValue("nickName"),
                avatarURL: item.stringValue("avatar").normalizedURLString,
                coverURL: item.stringValue("roomSrc").normalizedURLString,
                viewerCount: item.intValue("hot"),
                areaName: item.stringValue("cateName"),
                isLive: item.intValue("isLive") == 1
            )
        }
    }

    func fetchRoomDetail(roomId: String) async throws -> LiveRoom {
        let json = try await http.getJSON(
            urlString: "https://www.douyu.com/betard/\(roomId)",
            headers: defaultHeaders
        )
        guard let roomDict = json.dictValue("room") else {
            throw LiveServiceError.parseFailure("无法获取斗鱼房间详情")
        }
        let realRoomId = roomDict.stringValue("room_id", default: roomId)
        let showStatus = roomDict.intValue("show_status")
        let videoLoop = roomDict.intValue("videoLoop")
        let isLive = (showStatus == 1 && videoLoop == 0)

        return LiveRoom(
            platform: .douyu,
            roomId: realRoomId,
            title: roomDict.stringValue("room_name"),
            streamerName: roomDict.stringValue("nickname", default: "斗鱼主播"),
            avatarURL: roomDict.dictValue("avatar")?.stringValue("middle").normalizedURLString ?? "",
            coverURL: roomDict.stringValue("room_pic").normalizedURLString,
            viewerCount: roomDict.intValue("room_biz_all"),
            areaName: json.dictValue("game")?.stringValue("tag_name") ?? "",
            isLive: isLive
        )
    }

    func fetchPlayInfo(room: LiveRoom) async throws -> LivePlayInfo {
        let latestRoom = (try? await fetchRoomDetail(roomId: room.roomId)) ?? room
        guard latestRoom.isLive else {
            throw LiveServiceError.roomOffline
        }

        let realRoomId = latestRoom.roomId
        // 1. 获取斗鱼加密 JS 并通过本地 JavaScriptCore 计算签名参数
        let signParams = try await computeDouyuSignParams(roomId: realRoomId)

        // 2. 先请求默认码率，获取全部支持画质 (multirates) 与全部 CDN 线路 (cdnsWithName)
        let baseData = try await requestH5Play(roomId: realRoomId, signParams: signParams, cdn: "", rate: 0)

        let rateConfigs = baseData.arrayValue("multirates")
        let cdnConfigs = baseData.arrayValue("cdnsWithName")

        let targetRates: [(name: String, rate: Int)] = rateConfigs.isEmpty
            ? [("原画", 0), ("蓝光", 4), ("超清", 3), ("高清", 2)]
            : rateConfigs.map { ($0.stringValue("name", default: "默认"), $0.intValue("rate")) }

        let targetCdns: [(name: String, code: String)] = cdnConfigs.isEmpty
            ? [("主线路", baseData.stringValue("rtmp_cdn"))]
            : cdnConfigs.prefix(4).map { ($0.stringValue("name", default: "线路"), $0.stringValue("cdn")) }

        var qualities: [LiveStreamQuality] = []
        let playbackHeaders = [
            "User-Agent": HTTPClient.defaultUserAgent,
            "Referer": "https://www.douyu.com/\(realRoomId)"
        ]

        // 并发请求各个清晰度 + CDN 线路
        for (qIndex, rateInfo) in targetRates.enumerated() {
            var lines: [LiveStreamLine] = []

            await withTaskGroup(of: LiveStreamLine?.self) { group in
                for (cIndex, cdnInfo) in targetCdns.enumerated() {
                    group.addTask { [weak self] in
                        guard let self else { return nil }
                        let data: [String: Any]
                        if qIndex == 0 && cIndex == 0 {
                            data = baseData
                        } else if let fetched = try? await self.requestH5Play(
                            roomId: realRoomId,
                            signParams: signParams,
                            cdn: cdnInfo.code,
                            rate: rateInfo.rate
                        ) {
                            data = fetched
                        } else {
                            return nil
                        }

                        // 优先取 HLS (m3u8) 以便 Apple TV AVPlayer 原生播放
                        let hlsURLStr = data.stringValue("hls_url")
                        let rtmpURL = data.stringValue("rtmp_url")
                        let rtmpLive = data.stringValue("rtmp_live")

                        let candidateString: String
                        let format: LiveStreamLine.StreamFormat
                        if !hlsURLStr.isEmpty {
                            candidateString = hlsURLStr
                            format = .hls
                        } else if !rtmpURL.isEmpty && !rtmpLive.isEmpty {
                            candidateString = "\(rtmpURL)/\(rtmpLive)"
                            format = rtmpLive.contains(".m3u8") ? .hls : .flv
                        } else {
                            return nil
                        }

                        guard let url = URL(string: candidateString.normalizedURLString) else { return nil }
                        return LiveStreamLine(
                            id: "douyu_\(rateInfo.rate)_\(cdnInfo.code)_\(cIndex)",
                            name: "\(cdnInfo.name) (\(format == .hls ? "HLS" : "FLV"))",
                            url: url,
                            headers: playbackHeaders,
                            format: format
                        )
                    }
                }

                for await line in group {
                    if let line {
                        lines.append(line)
                    }
                }
            }

            if !lines.isEmpty {
                let priority = rateInfo.rate == 0 ? 1000 : rateInfo.rate * 100
                qualities.append(
                    LiveStreamQuality(
                        id: "douyu_q_\(rateInfo.rate)",
                        name: rateInfo.name,
                        sortPriority: priority,
                        lines: lines
                    )
                )
            }
        }

        qualities.sort { $0.sortPriority > $1.sortPriority }
        guard !qualities.isEmpty else {
            throw LiveServiceError.noPlayableStream("斗鱼未返回可播放流地址")
        }

        return LivePlayInfo(
            room: latestRoom,
            qualities: qualities,
            danmakuRoomId: realRoomId,
            danmakuToken: nil,
            danmakuHosts: ["wss://danmuproxy.douyu.com:8506/"]
        )
    }

    // MARK: - 斗鱼签名计算与 H5 流接口

    private func computeDouyuSignParams(roomId: String) async throws -> [String: String] {
        let json = try await http.getJSON(
            urlString: "https://www.douyu.com/swf_api/homeH5Enc",
            headers: defaultHeaders,
            queryItems: [URLQueryItem(name: "rids", value: roomId)]
        )
        guard let jsFunc = json.dictValue("data")?.stringValue("room\(roomId)"), !jsFunc.isEmpty else {
            throw LiveServiceError.parseFailure("斗鱼签名脚本获取失败")
        }

        let ts = Int(Date().timeIntervalSince1970)
        guard let queryResult = evaluateDouyuJS(jsCode: jsFunc, roomId: roomId, did: did, ts: ts) else {
            throw LiveServiceError.parseFailure("斗鱼本地签名计算失败")
        }

        var params: [String: String] = [:]
        for pair in queryResult.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                params[String(parts[0])] = String(parts[1])
            }
        }
        return params
    }

    private func evaluateDouyuJS(jsCode: String, roomId: String, did: String, ts: Int) -> String? {
        guard let context = JSContext() else { return nil }

        // 注入 CryptoJS.MD5 实现供斗鱼混淆脚本调用
        let md5Block: @convention(block) (String) -> String = { input in
            let digest = Insecure.MD5.hash(data: Data(input.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        context.setObject(md5Block, forKeyedSubscript: "__nativeMD5" as NSString)

        let shim = """
        var CryptoJS = {
            MD5: function(str) {
                var hex = __nativeMD5(String(str));
                return { toString: function() { return hex; } };
            }
        };
        \(jsCode)
        """
        context.evaluateScript(shim)
        guard let signFn = context.objectForKeyedSubscript("ub98484234"),
              let result = signFn.call(withArguments: [roomId, did, ts])?.toString(),
              !result.isEmpty,
              result != "undefined" else {
            return nil
        }
        return result
    }

    private func requestH5Play(
        roomId: String,
        signParams: [String: String],
        cdn: String,
        rate: Int
    ) async throws -> [String: Any] {
        var body = signParams
        body["cdn"] = cdn
        body["rate"] = "\(rate)"
        body["iar"] = "0"
        body["ive"] = "0"
        body["hevc"] = "0"
        body["fa"] = "0"

        let json = try await http.postFormJSON(
            urlString: "https://www.douyu.com/lapi/live/getH5Play/\(roomId)",
            body: body,
            headers: [
                "Referer": "https://www.douyu.com/\(roomId)",
                "Origin": "https://www.douyu.com",
                "User-Agent": HTTPClient.defaultUserAgent
            ]
        )
        guard json.intValue("error") == 0, let data = json.dictValue("data") else {
            let msg = json.stringValue("msg", default: "接口错误")
            throw LiveServiceError.noPlayableStream("斗鱼接口返回：\(msg)")
        }
        return data
    }

    private func parseRoomCard(_ dict: [String: Any]) -> LiveRoom? {
        let roomId = dict.stringValue("rid")
        guard !roomId.isEmpty else { return nil }
        return LiveRoom(
            platform: .douyu,
            roomId: roomId,
            title: dict.stringValue("rn"),
            streamerName: dict.stringValue("nn"),
            avatarURL: dict.stringValue("av").isEmpty ? "" : "https://apic.douyucdn.cn/upload/\(dict.stringValue("av"))_middle.jpg",
            coverURL: dict.stringValue("rs16").isEmpty
                ? dict.stringValue("rs1").normalizedURLString
                : dict.stringValue("rs16").normalizedURLString,
            viewerCount: dict.intValue("ol"),
            areaName: dict.stringValue("c2name"),
            isLive: true
        )
    }
}
