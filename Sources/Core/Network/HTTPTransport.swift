import Foundation

enum GatewayError: LocalizedError {
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .rejected(let message):
            return message
        }
    }
}

/// 线程安全服务端时钟偏差追踪器：通过官方响应头 Date 自动校准本机时钟漂移，降低 51203 误判
final class ServerClockTracker: @unchecked Sendable {
    static let shared = ServerClockTracker()

    private let lock = NSLock()
    private var rawOffsetMs: Int64 = 0
    private var hasSample = false
    private let httpDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return fmt
    }()

    private init() {}

    func observe(response: HTTPURLResponse) {
        let dateHeader = HTTPTransport.header(response, named: "Date")
        guard !dateHeader.isEmpty else { return }
        lock.lock()
        if let serverDate = httpDateFormatter.date(from: dateHeader) {
            // HTTP Date 为整秒截断值，取区间中值 (+500ms) 降低估算误差
            let estimatedServerMs = Int64((serverDate.timeIntervalSince1970 + 0.5) * 1000.0)
            let localMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            let delta = estimatedServerMs - localMs
            if abs(delta) <= 86_400_000 {
                rawOffsetMs = delta
                hasSample = true
            }
        }
        lock.unlock()
    }

    /// 仅当偏差 >= 1.5 秒时启用补偿，避免干扰已精准 NTP 对时的设备
    var appliedOffsetMs: Int64 {
        lock.lock()
        let offset = (hasSample && abs(rawOffsetMs) >= 1500) ? rawOffsetMs : 0
        lock.unlock()
        return offset
    }

    func nowServerEpochMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0) + appliedOffsetMs
    }
}

/// 独立底层 HTTP 传输层：负责标准桌面浏览器头构造、HTTP/2 小写 Set-Cookie 归一化解析与长轮询宽容处理
final class HTTPTransport: Sendable {
    private let session: URLSession
    private static let browserUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 45
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    struct RequestSpec {
        let baseURL: URL
        let pathAndQuery: String
        var method: String = "GET"
        var cookie: String? = nil
        var uid: String? = nil
        var bearerToken: String? = nil
        var referer: String? = nil
        var contentType: String? = nil
        var extraHeaders: [String: String] = [:]
        var body: Data? = nil
        var timeout: TimeInterval? = nil
        var logTag: String
        var silentLog: Bool = false
    }

    func execute(_ spec: RequestSpec) async throws -> (Data, HTTPURLResponse) {
        let req = buildURLRequest(spec)
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw GatewayError.rejected("服务端返回非 HTTP 响应")
            }
            ServerClockTracker.shared.observe(response: http)
            if !spec.silentLog {
                let code = (try? JSONValue.parse(data: data))?.firstInt("code", fallback: -1)
                let codeLabel = code.map(String.init) ?? "?"
                let path = req.url?.path ?? ""
                await recordLog(.network, "\(spec.logTag) \(path) -> HTTP \(http.statusCode), code=\(codeLabel)")
            }
            return (data, http)
        } catch let known as GatewayError {
            throw known
        } catch {
            await recordLog(.network, "\(spec.logTag) 失败: \(error.localizedDescription)")
            throw GatewayError.rejected("网络请求失败：\(error.localizedDescription)")
        }
    }

    func executeLongPoll(_ spec: RequestSpec) async throws -> (Data, HTTPURLResponse)? {
        let req = buildURLRequest(spec)
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw GatewayError.rejected("服务端返回非 HTTP 响应")
            }
            ServerClockTracker.shared.observe(response: http)
            return (data, http)
        } catch let known as GatewayError {
            throw known
        } catch let urlError as URLError where [
            .timedOut, .networkConnectionLost, .cancelled, .cannotConnectToHost, .notConnectedToInternet
        ].contains(urlError.code) {
            await recordLog(.network, "\(spec.logTag) 等待中 err=\(urlError.code.rawValue)")
            return nil
        } catch {
            await recordLog(.network, "\(spec.logTag) 异常: \(error.localizedDescription)")
            throw GatewayError.rejected("网络请求失败：\(error.localizedDescription)")
        }
    }

    private func buildURLRequest(_ spec: RequestSpec) -> URLRequest {
        let target = URL(string: spec.pathAndQuery, relativeTo: spec.baseURL) ?? spec.baseURL
        var req = URLRequest(url: target)
        req.httpMethod = spec.method
        req.httpBody = spec.body
        if let timeout = spec.timeout {
            req.timeoutInterval = timeout
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType = spec.contentType {
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        } else if spec.body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(spec.referer ?? (spec.baseURL.absoluteString + "/lesson/fullscreen/v3/"), forHTTPHeaderField: "Referer")
        req.setValue("ykt", forHTTPHeaderField: "xtbz")
        req.setValue("h5", forHTTPHeaderField: "x-client")
        req.setValue("h5", forHTTPHeaderField: "X-Client")
        if let cookie = spec.cookie, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if let uid = spec.uid, !uid.isEmpty {
            req.setValue(uid, forHTTPHeaderField: "X-UID")
        }
        if let bearer = spec.bearerToken, !bearer.isEmpty {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in spec.extraHeaders {
            req.setValue(value, forHTTPHeaderField: key)
        }
        return req
    }

    static func header(_ response: HTTPURLResponse, named target: String) -> String {
        for (k, v) in response.allHeaderFields {
            if String(describing: k).caseInsensitiveCompare(target) == .orderedSame {
                return String(describing: v)
            }
        }
        return ""
    }

    static func parseCookies(from response: HTTPURLResponse, url: URL) -> [HTTPCookie] {
        var normalizedHeaders: [String: String] = [:]
        for (rawKey, rawVal) in response.allHeaderFields {
            var keyName = String(describing: rawKey)
            if keyName.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
                keyName = "Set-Cookie"
            }
            normalizedHeaders[keyName] = String(describing: rawVal)
        }
        let standard = HTTPCookie.cookies(withResponseHeaderFields: normalizedHeaders, for: url)
        if !standard.isEmpty {
            return standard
        }
        var fallbackCookies: [HTTPCookie] = []
        for (key, value) in normalizedHeaders where key.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
            guard let pairText = value.split(separator: ";").first else { continue }
            let parts = pairText.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            let val = parts[1].trimmingCharacters(in: .whitespaces)
            let props: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: val,
                .path: "/",
                .domain: url.host ?? "www.yuketang.cn"
            ]
            if let cookie = HTTPCookie(properties: props) {
                fallbackCookies.append(cookie)
            }
        }
        return fallbackCookies
    }

    static func mergeCookieHeader(existing: String, incoming: [HTTPCookie]) -> String {
        var table: [String: String] = [:]
        for pair in existing.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                table[parts[0].trimmingCharacters(in: .whitespaces)] = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        for item in incoming {
            guard !item.value.isEmpty,
                  item.value.lowercased() != "deleted",
                  item.expiresDate == nil || item.expiresDate! > Date() else {
                continue
            }
            table[item.name] = item.value
        }
        return table.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "; ")
    }

    func recordLog(_ channel: TelemetryRecord.Channel, _ text: String) async {
        await MainActor.run {
            TelemetryStore.shared.append(channel, text)
        }
    }
}
