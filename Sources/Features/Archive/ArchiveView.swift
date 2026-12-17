import SwiftUI

/// 讲义库：12 小时离线缓存倒计时进度条 + 左滑一键导出整份 PDF
struct ArchiveView: View {
    @EnvironmentObject private var coordinator: WorkspaceCoordinator

    @State private var searchText = ""
    @State private var openingDeck: SlideDeck?
    @State private var exportingId: String?
    @State private var exportedURL: URL?
    @State private var showShare = false
    @State private var errorNotice: String?

    private var filteredRecords: [CachedDeckRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return coordinator.recentDecks }
        return coordinator.recentDecks.filter { $0.deck.title.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredRecords.isEmpty {
                    ContentUnavailableView(
                        "暂无离线讲义",
                        systemImage: "books.vertical",
                        description: Text("在「讲义台」打开示例课件或导入本地 PDF 后会缓存在这里")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .studioWallpaperBackground()
                } else {
                    List {
                        Section {
                            ForEach(filteredRecords) { record in
                                archiveRow(record)
                            }
                        } header: {
                            Text("离线缓存 (\(filteredRecords.count))")
                        } footer: {
                            Text("离线保留 12 小时，左滑可一键导出整份高清 PDF。")
                        }
                    }
                    .listStyle(.insetGrouped)
                    .studioWallpaperBackground()
                }
            }
            .navigationTitle("讲义库")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "搜索讲义")
            .refreshable { await coordinator.refreshRecentDecks() }
            .navigationDestination(item: $openingDeck) { deck in
                ClassroomDeckView(deck: deck)
                    .environmentObject(coordinator)
                    .toolbar(.hidden, for: .tabBar)
            }
            .sheet(isPresented: $showShare) {
                if let exportedURL {
                    ShareActivitySheet(items: [exportedURL])
                }
            }
            .alert("处理失败", isPresented: Binding(
                get: { errorNotice != nil },
                set: { if !$0 { errorNotice = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorNotice ?? "")
            }
            .onAppear { Task { await coordinator.refreshRecentDecks() } }
        }
    }

    private func archiveRow(_ record: CachedDeckRecord) -> some View {
        let isExporting = exportingId == record.id
        let ratio = remainingFraction(since: record.savedAt)

        return Button {
            openingDeck = record.deck
        } label: {
            HStack(spacing: 12) {
                if let first = record.deck.pages.first {
                    DeckSlideImage(url: first.imageURL, contentMode: .fill)
                        .frame(width: 76, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(record.deck.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 10) {
                        Text("\(record.deck.pages.count) 页")
                        Text(remainingTimeLabel(since: record.savedAt))
                            .foregroundStyle(ratio <= 0.25 ? StudioTheme.warning : .secondary)
                    }
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                    ProgressView(value: ratio)
                        .tint(ratio <= 0.25 ? StudioTheme.warning : StudioTheme.positive)
                }

                Spacer(minLength: 4)

                if isExporting {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                Task {
                    await DeckManifestStore.shared.remove(deckId: record.id)
                    await coordinator.refreshRecentDecks()
                }
            } label: {
                Label("移除", systemImage: "trash")
            }

            Button {
                exportPDF(record.deck)
            } label: {
                Label("PDF", systemImage: "doc.richtext")
            }
            .tint(StudioTheme.accent)
            .disabled(exportingId != nil)
        }
    }

    private func exportPDF(_ deck: SlideDeck) {
        exportingId = deck.id
        Task {
            do {
                let url = try await PdfDocumentMaker.render(deck: deck)
                await MainActor.run {
                    exportingId = nil
                    exportedURL = url
                    showShare = true
                }
            } catch {
                await MainActor.run {
                    exportingId = nil
                    errorNotice = error.localizedDescription
                }
            }
        }
    }

    private func remainingFraction(since savedAt: Date) -> Double {
        let ttl: TimeInterval = 12 * 3600
        let remaining = max(0, ttl - Date().timeIntervalSince(savedAt))
        return min(1.0, remaining / ttl)
    }

    private func remainingTimeLabel(since savedAt: Date) -> String {
        let ttl: TimeInterval = 12 * 3600
        let remaining = max(0, Int(ttl - Date().timeIntervalSince(savedAt)))
        let hours = remaining / 3600
        let minutes = (remaining % 3600) / 60
        if remaining <= 0 { return "即将过期" }
        return hours > 0 ? "剩余 \(hours)h \(minutes)m" : "剩余 \(minutes)m"
    }
}
