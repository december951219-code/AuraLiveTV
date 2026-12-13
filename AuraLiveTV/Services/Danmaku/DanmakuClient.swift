import Foundation
import Compression

/// 实时弹幕 WebSocket 客户端（原生支持 B站压缩二进制协议 + 斗鱼 STT 协议）
final class LiveDanmakuClient {
    var onMessage: ((DanmakuMessage) -> Void)?
    var onStatusChange: ((String) -> Void)?

    private var webSocketTask: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var isStopped = false
    private let session = URLSession(configuration: .default)

    func connect(playInfo: LivePlayInfo) {
        disconnect()
        isStopped = false

        switch playInfo.room.platform {
        case .bilibili:
            connectBilibili(playInfo: playInfo)
        case .douyu:
            connectDouyu(playInfo: playInfo)
        case .huya:
            onStatusChange?("虎牙弹幕待扩展（直播正常播放）")
        case .douyin:
            onStatusChange?("抖音弹幕需签名通道（直播正常播放）")
        }
    }

    func disconnect() {
        isStopped = true
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }

    // MARK: - 哔哩哔哩实时弹幕协议

    private func connectBilibili(playInfo: LivePlayInfo) {
        let urlString = playInfo.danmakuHosts.first ?? "wss://broadcastlv.chat.bilibili.com:443/sub"
        guard let url = URL(string: urlString), let roomIdInt = Int(playInfo.danmakuRoomId) else {
            onStatusChange?("B站弹幕地址无效")
            return
        }

        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()
        onStatusChange?("B站弹幕已连接")

        // 发送认证包 (op = 7)
        var authPayload: [String: Any] = [
            "uid": 0,
            "roomid": roomIdInt,
            "protover": 3,
            "platform": "web",
            "type": 2
        ]
        if let token = playInfo.danmakuToken, !token.isEmpty {
            authPayload["key"] = token
        }
        if let bodyData = try? JSONSerialization.data(withJSONObject: authPayload) {
            let packet = encodeBilibiliPacket(body: bodyData, operation: 7)
            task.send(.data(packet)) { _ in }
        }

        // 每 30 秒发送一次心跳包 (op = 2)
        heartbeatTask = Task { [weak self] in
            while let self, !self.isStopped, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !self.isStopped else { break }
                let hb = self.encodeBilibiliPacket(body: Data("[object Object]".utf8), operation: 2)
                self.webSocketTask?.send(.data(hb)) { _ in }
            }
        }

        // 持续接收消息
        receiveTask = Task { [weak self] in
            while let self, !self.isStopped, !Task.isCancelled {
                guard let ws = self.webSocketTask else { break }
                do {
                    let message = try await ws.receive()
                    if case .data(let data) = message {
                        self.decodeBilibiliPackets(data)
                    }
                } catch {
                    if !self.isStopped {
                        self.onStatusChange?("B站弹幕连接已断开")
                    }
                    break
                }
            }
        }
    }

    private func encodeBilibiliPacket(body: Data, operation: UInt32) -> Data {
        let totalLength = UInt32(16 + body.count)
        var header = Data()
        header.append(bigEndian: totalLength)
        header.append(bigEndian: UInt16(16))
        header.append(bigEndian: UInt16(1))
        header.append(bigEndian: operation)
        header.append(bigEndian: UInt32(1))
        header.append(body)
        return header
    }

    private func decodeBilibiliPackets(_ data: Data) {
        var offset = 0
        while offset + 16 <= data.count {
            let packetLength = Int(data.readUInt32BE(at: offset))
            let headerLength = Int(data.readUInt16BE(at: offset + 4))
            let protoVer = Int(data.readUInt16BE(at: offset + 6))
            let operation = Int(data.readUInt32BE(at: offset + 8))

            guard packetLength >= 16, offset + packetLength <= data.count, headerLength <= packetLength else {
                break
            }

            let bodyRange = (offset + headerLength)..<(offset + packetLength)
            let body = data.subdata(in: bodyRange)

            if operation == 5 {
                if protoVer == 0 {
                    parseBilibiliJSON(body)
                } else if protoVer == 2 {
                    // 标准 zlib 带 2 字节头，跳过后使用 raw deflate 解压
                    let deflated = body.count > 2 ? body.subdata(in: 2..<body.count) : body
                    if let decompressed = decompressBuffer(deflated, algorithm: COMPRESSION_ZLIB) {
                        decodeBilibiliPackets(decompressed)
                    }
                } else if protoVer == 3 {
                    if let decompressed = decompressBuffer(body, algorithm: COMPRESSION_BROTLI) {
                        decodeBilibiliPackets(decompressed)
                    }
                }
            }

            offset += packetLength
        }
    }

    private func parseBilibiliJSON(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let cmd = json.stringValue("cmd")
        guard cmd.hasPrefix("DANMU_MSG"), let info = json["info"] as? [Any], info.count >= 3 else { return }

        guard let text = info[1] as? String, !text.isEmpty else { return }
        var sender = ""
        if let userArr = info[2] as? [Any], userArr.count >= 2, let uname = userArr[1] as? String {
            sender = uname
        }
        var colorHex: UInt32 = 0xFFFFFF
        if let metaArr = info[0] as? [Any], metaArr.count >= 4 {
            if let num = metaArr[3] as? NSNumber {
                colorHex = num.uint32Value
            }
        }

        let msg = DanmakuMessage(sender: sender, content: text, colorHex: colorHex)
        onMessage?(msg)
    }

    private func decompressBuffer(_ input: Data, algorithm: compression_algorithm) -> Data? {
        guard !input.isEmpty else { return nil }
        let destinationCapacity = max(input.count * 12, 65_536)
        var output = Data(count: destinationCapacity)
        let decodedSize = output.withUnsafeMutableBytes { destPtr -> Int in
            guard let destBase = destPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return input.withUnsafeBytes { srcPtr -> Int in
                guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(destBase, destinationCapacity, srcBase, input.count, nil, algorithm)
            }
        }
        guard decodedSize > 0 else { return nil }
        output.count = decodedSize
        return output
    }

    // MARK: - 斗鱼实时弹幕协议 (STT)

    private func connectDouyu(playInfo: LivePlayInfo) {
        let urlString = playInfo.danmakuHosts.first ?? "wss://danmuproxy.douyu.com:8506/"
        guard let url = URL(string: urlString) else { return }

        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()
        onStatusChange?("斗鱼弹幕已连接")

        let loginMsg = "type@=loginreq/roomid@=\(playInfo.danmakuRoomId)/"
        let joinMsg = "type@=joingroup/rid@=\(playInfo.danmakuRoomId)/gid@=-9999/"

        task.send(.data(encodeDouyuPacket(loginMsg))) { _ in }
        task.send(.data(encodeDouyuPacket(joinMsg))) { _ in }

        heartbeatTask = Task { [weak self] in
            while let self, !self.isStopped, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                guard !self.isStopped else { break }
                let hb = self.encodeDouyuPacket("type@=mrkl/")
                self.webSocketTask?.send(.data(hb)) { _ in }
            }
        }

        receiveTask = Task { [weak self] in
            while let self, !self.isStopped, !Task.isCancelled {
                guard let ws = self.webSocketTask else { break }
                do {
                    let message = try await ws.receive()
                    if case .data(let data) = message {
                        self.decodeDouyuPackets(data)
                    }
                } catch {
                    if !self.isStopped {
                        self.onStatusChange?("斗鱼弹幕连接已断开")
                    }
                    break
                }
            }
        }
    }

    private func encodeDouyuPacket(_ message: String) -> Data {
        var payload = Data(message.utf8)
        payload.append(0)
        let bodyLength = UInt32(payload.count + 8)
        var data = Data()
        data.append(littleEndian: bodyLength)
        data.append(littleEndian: bodyLength)
        data.append(littleEndian: UInt16(689))
        data.append(littleEndian: UInt16(0))
        data.append(payload)
        return data
    }

    private func decodeDouyuPackets(_ data: Data) {
        var offset = 0
        while offset + 12 <= data.count {
            let packetLen = Int(data.readUInt32LE(at: offset))
            let totalSize = packetLen + 4
            guard packetLen > 8, offset + totalSize <= data.count else { break }

            let payload = data.subdata(in: (offset + 12)..<(offset + totalSize))
            if let text = String(data: payload, encoding: .utf8) {
                parseDouyuSTT(text)
            }
            offset += totalSize
        }
    }

    private func parseDouyuSTT(_ raw: String) {
        guard raw.contains("type@=chatmsg/") else { return }
        var fields: [String: String] = [:]
        for part in raw.split(separator: "/") {
            let kv = part.components(separatedBy: "@=")
            if kv.count == 2 {
                let key = kv[0]
                let val = kv[1]
                    .replacingOccurrences(of: "@S", with: "/")
                    .replacingOccurrences(of: "@A", with: "@")
                fields[key] = val
            }
        }
        guard let content = fields["txt"], !content.isEmpty else { return }
        let sender = fields["nn"] ?? ""
        let colorHex = douyuColorHex(fields["col"])
        onMessage?(DanmakuMessage(sender: sender, content: content, colorHex: colorHex))
    }

    private func douyuColorHex(_ col: String?) -> UInt32 {
        switch col {
        case "1": return 0xFF0000
        case "2": return 0x1E87F0
        case "3": return 0x7AC84B
        case "4": return 0xFF7F00
        case "5": return 0x9B39F4
        case "6": return 0xFF69B4
        default: return 0xFFFFFF
        }
    }
}

// MARK: - Data 字节序读写扩展

private extension Data {
    mutating func append(bigEndian value: UInt32) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func append(bigEndian value: UInt16) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func append(littleEndian value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func append(littleEndian value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    func readUInt32BE(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[offset]) << 24
        let b1 = UInt32(self[offset + 1]) << 16
        let b2 = UInt32(self[offset + 2]) << 8
        let b3 = UInt32(self[offset + 3])
        return b0 | b1 | b2 | b3
    }

    func readUInt16BE(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[offset])
        let b1 = UInt32(self[offset + 1]) << 8
        let b2 = UInt32(self[offset + 2]) << 16
        let b3 = UInt32(self[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}
