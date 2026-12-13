import Foundation
import CryptoKit

/// 虎牙直播平台服务
final class HuyaService: LivePlatformService {
    let platform: LivePlatform = .huya
    private let http = HTTPClient.shared

    private let defaultHeaders: [String: String] = [
        "Referer": "https://www.huya.com/",
        "Origin": "https://www.huya.com",
        "User-Agent": HTTPClient.defaultUserAgent
    ]

    func fetchRecommendedRooms(page: Int) async throws -> [LiveRoom] {
        let json = try await http.getJSON(
            urlString: "https://www.huya.com/cache.php",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "m", value: "LiveList"),
                URLQueryItem(name: "do", value: "getLiveListByPage"),
                URLQueryItem(name: "gameId", value: "0"),
                URLQueryItem(name: "tagAll", value: "0"),
                URLQueryItem(name: "page", value: "\(page)")
            ]
        )
        guard let datas = json.dictValue("data")?.arrayValue("datas") else {
            throw LiveServiceError.parseFailure("虎牙推荐列表为空")
        }
        return datas.compactMap { parseRoomCard($0) }
    }

    func fetchCategories() async throws -> [LiveCategory] {
        let parents: [(String, String)] = [
            ("1", "网游竞技"),
            ("2", "单机热游"),
            ("8", "娱乐天地"),
            ("3", "手游休闲")
        ]

        var result: [LiveCategory] = []
        for (bussType, name) in parents {
            var subs: [LiveCategory] = []
            if let json = try? await http.getJSON(
                urlString: "https://live.cdn.huya.com/liveconfig/game/bussLive",
                headers: defaultHeaders,
                queryItems: [URLQueryItem(name: "bussType", value: bussType)]
            ) {
                let items = json.arrayValue("data")
                subs = items.compactMap { item in
                    let gid = item.stringValue("gid")
                    let gname = item.stringValue("gameFullName")
                    guard !gid.isEmpty, !gname.isEmpty else { return nil }
                    return LiveCategory(
                        id: gid,
                        platform: .huya,
                        name: gname,
                        parentId: bussType,
                        iconURL: "https://huyaimg.msstatic.com/cdnimage/game/\(gid)-MS.jpg"
                    )
                }
            }
            result.append(LiveCategory(id: bussType, platform: .huya, name: name, subCategories: subs))
        }
        return result
    }

    func fetchCategoryRooms(category: LiveCategory, page: Int) async throws -> [LiveRoom] {
        let gameId = category.parentId == nil ? "0" : category.id
        let json = try await http.getJSON(
            urlString: "https://www.huya.com/cache.php",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "m", value: "LiveList"),
                URLQueryItem(name: "do", value: "getLiveListByPage"),
                URLQueryItem(name: "gameId", value: gameId),
                URLQueryItem(name: "tagAll", value: "0"),
                URLQueryItem(name: "page", value: "\(page)")
            ]
        )
        guard let datas = json.dictValue("data")?.arrayValue("datas") else { return [] }
        return datas.compactMap { parseRoomCard($0) }
    }

    func searchRooms(keyword: String, page: Int) async throws -> [LiveRoom] {
        let start = max(0, (page - 1) * 20)
        let json = try await http.getJSON(
            urlString: "https://search.cdn.huya.com/",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "m", value: "Search"),
                URLQueryItem(name: "do", value: "getSearchContent"),
                URLQueryItem(name: "q", value: keyword),
                URLQueryItem(name: "uid", value: "0"),
                URLQueryItem(name: "v", value: "4"),
                URLQueryItem(name: "typ", value: "-5"),
                URLQueryItem(name: "livestate", value: "0"),
                URLQueryItem(name: "rows", value: "20"),
                URLQueryItem(name: "start", value: "\(start)")
            ]
        )
        guard let docs = json.dictValue("response")?.dictValue("3")?.arrayValue("docs") else {
            return []
        }
        return docs.compactMap { item in
            let roomId = item.stringValue("room_id")
            guard !roomId.isEmpty else { return nil }
            return LiveRoom(
                platform: .huya,
                roomId: roomId,
                title: item.stringValue("live_intro", default: item.stringValue("game_nick")),
                streamerName: item.stringValue("game_nick"),
                avatarURL: item.stringValue("game_avatarUrl180").normalizedURLString,
                coverURL: item.stringValue("game_screenshot").normalizedURLString,
                viewerCount: item.intValue("game_total_count"),
                areaName: item.stringValue("gameName"),
                isLive: item.intValue("gameLiveOn") == 1
            )
        }
    }

    func fetchRoomDetail(roomId: String) async throws -> LiveRoom {
        let json = try await http.getJSON(
            urlString: "https://mp.huya.com/cache.php",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "m", value: "Live"),
                URLQueryItem(name: "do", value: "profileRoom"),
                URLQueryItem(name: "roomid", value: roomId)
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("虎牙房间信息为空")
        }
        let profile = data.dictValue("profileInfo") ?? [:]
        let liveData = data.dictValue("liveData") ?? [:]
        let isLive = data.stringValue("liveStatus").uppercased() == "ON"

        return LiveRoom(
            platform: .huya,
            roomId: roomId,
            title: liveData.stringValue("introduction", default: profile.stringValue("nick")),
            streamerName: profile.stringValue("nick", default: "虎牙主播"),
            avatarURL: profile.stringValue("avatar180").normalizedURLString,
            coverURL: liveData.stringValue("screenshot").normalizedURLString,
            viewerCount: liveData.intValue("totalCount"),
            areaName: liveData.stringValue("gameFullName"),
            isLive: isLive
        )
    }

    func fetchPlayInfo(room: LiveRoom) async throws -> LivePlayInfo {
        let json = try await http.getJSON(
            urlString: "https://mp.huya.com/cache.php",
            headers: defaultHeaders,
            queryItems: [
                URLQueryItem(name: "m", value: "Live"),
                URLQueryItem(name: "do", value: "profileRoom"),
                URLQueryItem(name: "roomid", value: room.roomId)
            ]
        )
        guard let data = json.dictValue("data") else {
            throw LiveServiceError.parseFailure("虎牙播放信息返回为空")
        }
        guard data.stringValue("liveStatus").uppercased() == "ON" else {
            throw LiveServiceError.roomOffline
        }

        let profile = data.dictValue("profileInfo") ?? [:]
        let liveData = data.dictValue("liveData") ?? [:]
        let updatedRoom = LiveRoom(
            platform: .huya,
            roomId: room.roomId,
            title: liveData.stringValue("introduction", default: room.title),
            streamerName: profile.stringValue("nick", default: room.streamerName),
            avatarURL: profile.stringValue("avatar180", default: room.avatarURL).normalizedURLString,
            coverURL: liveData.stringValue("screenshot", default: room.coverURL).normalizedURLString,
            viewerCount: liveData.intValue("totalCount", default: room.viewerCount),
            areaName: liveData.stringValue("gameFullName", default: room.areaName),
            isLive: true
        )

        guard let streamDict = data.dictValue("stream") else {
            throw LiveServiceError.noPlayableStream("虎牙流字段缺失")
        }

        let baseStreamList = streamDict.arrayValue("baseSteamInfoList")
        guard !baseStreamList.isEmpty else {
            throw LiveServiceError.noPlayableStream("虎牙暂无可用推流线路")
        }

        // 解析可用画质列表（比特率）
        let rateItems = streamDict.dictValue("flv")?.arrayValue("rateArray") ?? []
        var bitRates: [(name: String, ratio: Int)] = []
        for item in rateItems {
            let name = item.stringValue("sDisplayName")
            let ratio = item.intValue("iBitRate")
            if !name.isEmpty {
                bitRates.append((name, ratio))
            }
        }
        if bitRates.isEmpty {
            bitRates = [
                ("原画", 0),
                ("蓝光4M", 4000),
                ("超清", 2000),
                ("高清", 500)
            ]
        }

        let uid = Int64(profile.stringValue("uid")) ?? Int64.random(in: 1_234_000_000...1_234_999_999)
        let playbackHeaders = [
            "User-Agent": "HYSDK(Windows, 30000002)_APP(pc_exe&7030003&officia)_SDK(trans&2.29.0.5493)",
            "Referer": "https://www.huya.com/"
        ]

        var qualities: [LiveStreamQuality] = []
        for (qIdx, rate) in bitRates.enumerated() {
            var lines: [LiveStreamLine] = []
            for (lIdx, streamInfo) in baseStreamList.enumerated() {
                let cdn = streamInfo.stringValue("sCdnType", default: "CDN\(lIdx + 1)")
                let hlsBase = streamInfo.stringValue("sHlsUrl").normalizedURLString
                let streamName = streamInfo.stringValue("sStreamName")
                let suffix = streamInfo.stringValue("sHlsUrlSuffix", default: "m3u8")
                let antiCode = streamInfo.stringValue("sHlsAntiCode")

                guard !hlsBase.isEmpty, !streamName.isEmpty else { continue }
                let signedQuery = buildAntiCode(rawAntiCode: antiCode, streamName: streamName, uid: uid, ratio: rate.ratio)
                let finalURLString = "\(hlsBase)/\(streamName).\(suffix)?\(signedQuery)"
                guard let url = URL(string: finalURLString) else { continue }

                lines.append(
                    LiveStreamLine(
                        id: "huya_\(cdn)_\(rate.ratio)_\(lIdx)",
                        name: "\(cdnDisplayName(cdn)) · HLS",
                        url: url,
                        headers: playbackHeaders,
                        format: .hls
                    )
                )
            }

            if !lines.isEmpty {
                let priority = rate.ratio == 0 ? 100_000 : (rate.ratio > 0 ? rate.ratio : (10_000 - qIdx))
                qualities.append(
                    LiveStreamQuality(
                        id: "huya_q_\(rate.ratio)_\(qIdx)",
                        name: rate.name,
                        sortPriority: priority,
                        lines: lines
                    )
                )
            }
        }

        qualities.sort { $0.sortPriority > $1.sortPriority }
        guard !qualities.isEmpty else {
            throw LiveServiceError.noPlayableStream("未能生成虎牙 HLS 播放地址")
        }

        let topSid = data.dictValue("chTopId")?.stringValue("lChannelId") ?? room.roomId
        return LivePlayInfo(
            room: updatedRoom,
            qualities: qualities,
            danmakuRoomId: topSid,
            danmakuToken: nil,
            danmakuHosts: ["wss://cdnws.api.huya.com"]
        )
    }

    // MARK: - 虎牙防盗链签名算法

    private func buildAntiCode(rawAntiCode: String, streamName: String, uid: Int64, ratio: Int) -> String {
        let decoded = rawAntiCode.replacingOccurrences(of: "&amp;", with: "&")
        var params: [String: String] = [:]
        for pair in decoded.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                let key = String(parts[0])
                let val = String(parts[1]).removingPercentEncoding ?? String(parts[1])
                params[key] = val
            }
        }

        let ctype = params["ctype"] ?? "huya_live"
        let t = params["t"] ?? "100"
        let fs = params["fs"] ?? "bgct"
        let fmEncoded = params["fm"] ?? ""
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let seqid = "\(uid + nowMs)"
        let wsTime = String(format: "%x", Int64(Date().timeIntervalSince1970) + 21600)

        let hashPrefix = md5Hex("\(seqid)|\(ctype)|\(t)")
        var fmDecoded = ""
        if let fmData = Data(base64Encoded: fmEncoded), let str = String(data: fmData, encoding: .utf8) {
            fmDecoded = str
        }
        let secretInput = fmDecoded
            .replacingOccurrences(of: "$0", with: "\(uid)")
            .replacingOccurrences(of: "$1", with: streamName)
            .replacingOccurrences(of: "$2", with: hashPrefix)
            .replacingOccurrences(of: "$3", with: wsTime)

        let wsSecret = fmDecoded.isEmpty ? (params["wsSecret"] ?? "") : md5Hex(secretInput)

        var queryPairs: [String] = [
            "wsSecret=\(wsSecret)",
            "wsTime=\(wsTime)",
            "seqid=\(seqid)",
            "ctype=\(ctype)",
            "ver=1",
            "fs=\(fs)",
            "u=\(uid)",
            "t=\(t)",
            "sv=2401090219"
        ]
        if ratio > 0 {
            queryPairs.append("ratio=\(ratio)")
        }
        return queryPairs.joined(separator: "&")
    }

    private func md5Hex(_ input: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func cdnDisplayName(_ code: String) -> String {
        switch code.uppercased() {
        case "AL": return "阿里云线路"
        case "TX": return "腾讯云线路"
        case "HW": return "华为云线路"
        case "HS": return "火山云线路"
        case "WS": return "网宿线路"
        case "HY": return "虎牙自建"
        default: return "\(code) 线路"
        }
    }

    private func parseRoomCard(_ dict: [String: Any]) -> LiveRoom? {
        let roomId = dict.stringValue("profileRoom")
        guard !roomId.isEmpty else { return nil }
        return LiveRoom(
            platform: .huya,
            roomId: roomId,
            title: dict.stringValue("introduction", default: dict.stringValue("roomName")),
            streamerName: dict.stringValue("nick"),
            avatarURL: dict.stringValue("avatar180").normalizedURLString,
            coverURL: dict.stringValue("screenshot").normalizedURLString,
            viewerCount: dict.intValue("totalCount"),
            areaName: dict.stringValue("gameFullName"),
            isLive: true
        )
    }
}
