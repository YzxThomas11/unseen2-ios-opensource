import Foundation

/// BYOK AI 解析结果
struct CloudAiAnswer: Equatable, Sendable {
    let mode: String
    let title: String
    let explain: String
}

/// 社区笔记/帖子模型
struct CommunityPost: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let authorName: String
    let title: String
    let content: String
    let tag: String
    let visibility: String
    let createdAtMs: Int64
    var views: Int
    var likeCount: Int
    var likedByMe: Bool
    var replies: [CommunityReply]
}

struct CommunityReply: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let authorName: String
    let content: String
    let createdAtMs: Int64
}

struct CloudCompanionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 开源版客户端：
/// 1. AI 伴学完全采用 BYOK（用户自带 API Key 直连 DeepSeek / OpenAI 兼容接口，不经过任何第三方作者服务器）
/// 2. 社区笔记默认本地持久化，开箱即可发布/点赞/追评/公开或私密管理
final class CloudCompanionClient: ObservableObject {
    static let shared = CloudCompanionClient()

    private let defaults = UserDefaults.standard
    private let baseUrlKey = "unseen_open_ai_base_url"
    private let modelKey = "unseen_open_ai_model"
    private let apiKeyKey = "unseen_open_ai_api_key"
    private let nicknameKey = "unseen_open_user_nickname"
    private let postsFileURL: URL

    @Published var aiBaseURL: String {
        didSet { defaults.set(aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: baseUrlKey) }
    }
    @Published var aiModel: String {
        didSet { defaults.set(aiModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: modelKey) }
    }
    @Published var aiApiKey: String {
        didSet { defaults.set(aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: apiKeyKey) }
    }
    @Published var userNickname: String {
        didSet { defaults.set(userNickname.trimmingCharacters(in: .whitespacesAndNewlines), forKey: nicknameKey) }
    }

    var isAiConfigured: Bool {
        !aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private init() {
        aiBaseURL = defaults.string(forKey: baseUrlKey) ?? "https://api.deepseek.com"
        aiModel = defaults.string(forKey: modelKey) ?? "deepseek-chat"
        aiApiKey = defaults.string(forKey: apiKeyKey) ?? ""
        userNickname = defaults.string(forKey: nicknameKey) ?? "开源体验同学"

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        postsFileURL = docs.appendingPathComponent("unseen_open_community_posts.json")
        seedInitialPostsIfNeeded()
    }

    /// 手机端直连用户自己配置的 OpenAI / DeepSeek 兼容接口
    func askAiDirect(slideText: String, mode: String, userPrompt: String) async throws -> CloudAiAnswer {
        let key = aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw CloudCompanionError(message: "请先在「设置 → AI 伴学配置 (BYOK)」填入你自己的 API Key。")
        }

        let cleanBase = aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointString = cleanBase.hasSuffix("/v1") ? "\(cleanBase)/chat/completions" : "\(cleanBase)/v1/chat/completions"
        guard let url = URL(string: endpointString) else {
            throw CloudCompanionError(message: "API Base URL 格式无效")
        }

        let sysPrompt: String
        if mode == "lecture" {
            sysPrompt = "你是专业学术课件翻译与知识点精讲助手。请用简体中文提炼本页核心概念、翻译外文专业术语，并分点给出精炼总结。首行输出简短主题标题，空一行后输出清晰分点解析。"
        } else {
            sysPrompt = "你是耐心严谨的课堂学习助手。请结合课件文字精准解答用户的问题；若内容包含外文或公式，请附带简洁中文解释。首行给出精炼核心结论，空一行后输出详细说明。"
        }

        let combinedUser = [
            userPrompt.isEmpty ? "请帮我翻译并精讲这一页课件的核心知识点。" : "我的问题：\(userPrompt)",
            slideText.isEmpty ? "" : "本页课件识别内容：\n\(slideText)"
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")

        let payload: [String: Any] = [
            "model": aiModel.isEmpty ? "deepseek-chat" : aiModel,
            "temperature": 0.3,
            "messages": [
                ["role": "system", "content": sysPrompt],
                ["role": "user", "content": combinedUser]
            ]
        ]

        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw CloudCompanionError(message: "模型接口返回 HTTP \(http.statusCode)：\(msg.prefix(120))")
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw CloudCompanionError(message: "未能解析大模型返回内容")
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.components(separatedBy: .newlines)
        let title = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "AI 伴学解析"
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return CloudAiAnswer(
            mode: mode,
            title: title,
            explain: body.isEmpty ? trimmed : body
        )
    }

    // MARK: - 社区本地笔记流 CRUD

    func loadPosts() -> [CommunityPost] {
        guard let data = try? Data(contentsOf: postsFileURL),
              let posts = try? JSONDecoder().decode([CommunityPost].self, from: data) else {
            return []
        }
        return posts.sorted { $0.createdAtMs > $1.createdAtMs }
    }

    func savePosts(_ posts: [CommunityPost]) {
        guard let data = try? JSONEncoder().encode(posts) else { return }
        try? data.write(to: postsFileURL, options: .atomic)
    }

    private func seedInitialPostsIfNeeded() {
        guard !FileManager.default.fileExists(atPath: postsFileURL.path) else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let seeded: [CommunityPost] = [
            CommunityPost(
                id: "seed-1",
                authorName: "Unseen 2 开源版",
                title: "欢迎体验 Unseen 2 内测版（GPL-3.0 开源合规版）",
                content: "【课程/知识点】\n本版本完全剥离第三方私有接口，支持从「文件」App 导入任意 PDF 课件、720P+ 超清画质增强、12 小时离线倒计时、以及自带 API Key（BYOK）的同屏 AI 翻译与精讲！\n\n【避坑建议】\n在「设置 → AI 伴学配置」填入自己的 DeepSeek API Key 即可体验同屏 AI 伴学。",
                tag: "心得分享",
                visibility: "public",
                createdAtMs: now - 3600_000,
                views: 42,
                likeCount: 12,
                likedByMe: false,
                replies: [
                    CommunityReply(id: "r-1", authorName: "测试同学", content: "PDF 一键导入和 12 小时进度条太好用了！", createdAtMs: now - 1800_000)
                ]
            ),
            CommunityPost(
                id: "seed-2",
                authorName: "计网课代表",
                title: "求问：快重传和快恢复的门限值 ssthresh 什么时候减半？",
                content: "【问题背景】\n复习到 TCP 拥塞控制这一节，遇到超时重传和 3 个冗余 ACK 两种情况。\n\n【希望得到的帮助】\n这两种情况下 cwnd 和 ssthresh 的变化有什么区别？",
                tag: "求助",
                visibility: "public",
                createdAtMs: now - 7200_000,
                views: 28,
                likeCount: 6,
                likedByMe: false,
                replies: []
            )
        ]
        savePosts(seeded)
    }
}
