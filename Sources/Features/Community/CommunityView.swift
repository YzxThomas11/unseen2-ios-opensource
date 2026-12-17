import SwiftUI

/// 学习笔记社区：支持醒目大号发帖按钮、公开/私密、彩色线框标签、自动模板、点赞、追评与浏览量统计
struct CommunityView: View {
    @ObservedObject private var client = CloudCompanionClient.shared
    @State private var posts: [CommunityPost] = []
    @State private var showNewPostSheet = false

    var body: some View {
        NavigationStack {
            List {
                if posts.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "还没有讨论",
                            systemImage: "bubble.left.and.bubble.right",
                            description: Text("点击右上角 + 发布第一条学习笔记或求助")
                        )
                    }
                } else {
                    Section {
                        ForEach($posts) { $post in
                            NavigationLink {
                                CommunityPostDetailView(post: $post) {
                                    client.savePosts(posts)
                                }
                            } label: {
                                postRow(post)
                            }
                        }
                    } header: {
                        Text("全部笔记与讨论 (\(posts.count))")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .studioWallpaperBackground()
            .navigationTitle("社区")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNewPostSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(StudioTheme.accent, in: Circle())
                            .shadow(color: StudioTheme.accent.opacity(0.35), radius: 4, y: 2)
                    }
                    .accessibilityLabel("发布帖子")
                }
            }
            .onAppear {
                if posts.isEmpty {
                    posts = client.loadPosts()
                }
            }
            .sheet(isPresented: $showNewPostSheet) {
                NewCommunityPostSheet(authorName: client.userNickname) { created in
                    posts.insert(created, at: 0)
                    client.savePosts(posts)
                }
            }
        }
    }

    private func postRow(_ post: CommunityPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(post.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                CommunityTagBadge(tag: post.tag)

                if post.visibility == "private" {
                    Text("私密")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(Color.secondary.opacity(0.45), lineWidth: 0.8)
                        )
                }
            }

            Text(post.content)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 14) {
                Text(post.authorName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(StudioTheme.accent)

                Label("\(post.views)", systemImage: "eye")
                Label("\(post.likeCount)", systemImage: post.likedByMe ? "heart.fill" : "heart")
                    .foregroundStyle(post.likedByMe ? StudioTheme.destructive : .secondary)
                Label("\(post.replies.count)", systemImage: "bubble.right")

                Spacer()

                Text(formatRelativeTime(post.createdAtMs))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct CommunityPostDetailView: View {
    @Binding var post: CommunityPost
    let onChanged: () -> Void

    @ObservedObject private var client = CloudCompanionClient.shared
    @State private var replyDraft = ""

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(post.title)
                            .font(.title3.weight(.semibold))
                        CommunityTagBadge(tag: post.tag)
                    }

                    HStack(spacing: 12) {
                        Text(post.authorName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(StudioTheme.accent)
                        Text(formatRelativeTime(post.createdAtMs))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Label("\(post.views) 次浏览", systemImage: "eye")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text(post.content)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)

                    HStack(spacing: 14) {
                        Button {
                            post.likedByMe.toggle()
                            post.likeCount += post.likedByMe ? 1 : -1
                            onChanged()
                        } label: {
                            Label("\(post.likeCount)", systemImage: post.likedByMe ? "heart.fill" : "heart")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(post.likedByMe ? StudioTheme.destructive : .primary)
                        }
                        .buttonStyle(.bordered)

                        Label("\(post.replies.count) 条评论", systemImage: "bubble.right")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack(spacing: 10) {
                    TextField("写下你的评论…", text: $replyDraft, axis: .vertical)
                        .lineLimit(1...4)
                    Button("发送") {
                        let text = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        let reply = CommunityReply(
                            id: UUID().uuidString,
                            authorName: client.userNickname,
                            content: text,
                            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
                        )
                        post.replies.append(reply)
                        replyDraft = ""
                        onChanged()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                ForEach(post.replies) { reply in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(reply.authorName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(StudioTheme.accent)
                            Spacer()
                            Text(formatRelativeTime(reply.createdAtMs))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(reply.content)
                            .font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("全部评论 (\(post.replies.count))")
            }
        }
        .listStyle(.insetGrouped)
        .studioWallpaperBackground()
        .navigationTitle("帖子详情")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            post.views += 1
            onChanged()
        }
    }
}

private struct NewCommunityPostSheet: View {
    let authorName: String
    let onCreated: (CommunityPost) -> Void

    enum PostTag: String, CaseIterable, Identifiable {
        case help = "求助"
        case share = "心得分享"
        case fun = "有趣轶事"

        var id: String { rawValue }

        var templateText: String {
            switch self {
            case .help:
                return "【问题背景】\n\n【已尝试思路】\n\n【希望得到的帮助】\n"
            case .share:
                return "【课程/知识点】\n\n【核心收获】\n\n【避坑建议】\n"
            case .fun:
                return "【发生场景】\n\n【事情经过】\n"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var selectedTag: PostTag = .help
    @State private var visibility = "public"
    @State private var content = PostTag.help.templateText
    @State private var lastAppliedTemplate = PostTag.help.templateText

    var body: some View {
        NavigationStack {
            Form {
                Section("分类与可见性") {
                    Picker("评论类型", selection: $selectedTag) {
                        ForEach(PostTag.allCases) { tag in
                            Text(tag.rawValue).tag(tag)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedTag) { _, newTag in
                        if content == lastAppliedTemplate || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            content = newTag.templateText
                            lastAppliedTemplate = newTag.templateText
                        }
                    }

                    Picker("可见范围", selection: $visibility) {
                        Text("公开（所有人可见）").tag("public")
                        Text("私密（仅自己可见）").tag("private")
                    }
                }

                Section("标题") {
                    TextField("输入帖子标题", text: $title)
                }

                Section {
                    TextEditor(text: $content)
                        .frame(minHeight: 150)
                } header: {
                    HStack {
                        Text("内容（已生成简要模板，可保留或清空）")
                        Spacer()
                        Button("清空模板") { content = "" }
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("发布新帖")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("发布") {
                        let created = CommunityPost(
                            id: UUID().uuidString,
                            authorName: authorName,
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                            tag: selectedTag.rawValue,
                            visibility: visibility,
                            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                            views: 1,
                            likeCount: 0,
                            likedByMe: false,
                            replies: []
                        )
                        onCreated(created)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct CommunityTagBadge: View {
    let tag: String

    private var badgeColor: Color {
        switch tag {
        case "求助": return Color(red: 0.90, green: 0.28, blue: 0.28)
        case "心得分享": return Color(red: 0.85, green: 0.60, blue: 0.08)
        case "有趣轶事": return Color(red: 0.14, green: 0.56, blue: 0.95)
        default: return Color.secondary
        }
    }

    var body: some View {
        Text(tag)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(badgeColor, lineWidth: 1)
            )
    }
}

private func formatRelativeTime(_ epochMs: Int64) -> String {
    guard epochMs > 0 else { return "" }
    let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000.0)
    let fmt = RelativeDateTimeFormatter()
    fmt.locale = Locale(identifier: "zh_CN")
    fmt.unitsStyle = .short
    return fmt.localizedString(for: date, relativeTo: Date())
}
