import Foundation

/// 通用网络请求辅助工具
final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        self.session = URLSession(configuration: config)
    }

    static let defaultUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"

    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    func getData(
        urlString: String,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) async throws -> (Data, HTTPURLResponse) {
        guard var components = URLComponents(string: urlString) else {
            throw LiveServiceError.invalidURL
        }
        if !queryItems.isEmpty {
            var existing = components.queryItems ?? []
            existing.append(contentsOf: queryItems)
            components.queryItems = existing
        }
        guard let url = components.url else {
            throw LiveServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw LiveServiceError.networkFailure("无效的 HTTP 响应")
            }
            return (data, httpResponse)
        } catch let err as LiveServiceError {
            throw err
        } catch {
            throw LiveServiceError.networkFailure(error.localizedDescription)
        }
    }

    func getJSON(
        urlString: String,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) async throws -> [String: Any] {
        let (data, _) = try await getData(urlString: urlString, headers: headers, queryItems: queryItems)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LiveServiceError.parseFailure("响应不是合法的 JSON 对象")
        }
        return object
    }

    func getString(
        urlString: String,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) async throws -> (String, HTTPURLResponse) {
        let (data, response) = try await getData(urlString: urlString, headers: headers, queryItems: queryItems)
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw LiveServiceError.parseFailure("文本解码失败")
        }
        return (text, response)
    }

    func postFormJSON(
        urlString: String,
        body: [String: String],
        headers: [String: String] = [:]
    ) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else {
            throw LiveServiceError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let encodedBody = body
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
        request.httpBody = encodedBody.data(using: .utf8)

        let (data, _) = try await session.data(for: request)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LiveServiceError.parseFailure("POST 响应不是合法的 JSON")
        }
        return object
    }
}

/// 字符串安全提取辅助
extension Dictionary where Key == String, Value == Any {
    func stringValue(_ key: String, default fallback: String = "") -> String {
        if let str = self[key] as? String { return str }
        if let num = self[key] as? NSNumber { return num.stringValue }
        return fallback
    }

    func intValue(_ key: String, default fallback: Int = 0) -> Int {
        if let num = self[key] as? Int { return num }
        if let num = self[key] as? NSNumber { return num.intValue }
        if let str = self[key] as? String, let val = Int(str) { return val }
        return fallback
    }

    func dictValue(_ key: String) -> [String: Any]? {
        self[key] as? [String: Any]
    }

    func arrayValue(_ key: String) -> [[String: Any]] {
        self[key] as? [[String: Any]] ?? []
    }
}

extension String {
    /// 统一补全 // 开头的 URL 为 https://
    var normalizedURLString: String {
        if hasPrefix("//") {
            return "https:\(self)"
        }
        if hasPrefix("http://") {
            return replacingOccurrences(of: "http://", with: "https://")
        }
        return self
    }
}
