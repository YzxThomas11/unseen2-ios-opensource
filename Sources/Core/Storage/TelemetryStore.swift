import Foundation

struct TelemetryRecord: Identifiable, Equatable, Sendable {
    enum Channel: String, Sendable {
        case auth = "AUTH"
        case network = "HTTP"
        case realtime = "WS"
        case storage = "DISK"
        case location = "GPS"
    }

    let id = UUID()
    let timestamp: Date
    let channel: Channel
    let detail: String
}

/// 进程内脱敏诊断日志收集器：自动过滤登录 Cookie 与 Bearer 令牌，保留最近 200 条记录
@MainActor
final class TelemetryStore: ObservableObject {
    static let shared = TelemetryStore()

    @Published private(set) var records: [TelemetryRecord] = []
    private let capacity = 200

    private init() {}

    func append(_ channel: TelemetryRecord.Channel, _ rawText: String) {
        let cleaned = sanitize(rawText)
        records.append(TelemetryRecord(timestamp: Date(), channel: channel, detail: cleaned))
        if records.count > capacity {
            records.removeFirst(records.count - capacity)
        }
    }

    func wipe() {
        records.removeAll()
    }

    func exportPlainText() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return records.map { entry in
            "[\(fmt.string(from: entry.timestamp))][\(entry.channel.rawValue)] \(entry.detail)"
        }.joined(separator: "\n")
    }

    private func sanitize(_ input: String) -> String {
        let rules: [(String, String)] = [
            ("(sessionid|csrftoken|sid)=[^;\\s]+", "$1=***"),
            ("Bearer\\s+[A-Za-z0-9._-]+", "Bearer ***"),
            ("\"auth\"\\s*:\\s*\"[^\"]+\"", "\"auth\":\"***\""),
            ("([?&](?:s|ticket)=)[^&\\s]+", "$1***"),
            ("\"(?:ticket|qrContent)\"\\s*:\\s*\"[^\"]+\"", "\"ticket\":\"***\"")
        ]
        var output = input
        for (pattern, replacement) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(output.startIndex..., in: output)
                output = regex.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: replacement)
            }
        }
        return output
    }
}
