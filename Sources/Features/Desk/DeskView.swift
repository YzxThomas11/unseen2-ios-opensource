import SwiftUI
import UniformTypeIdentifiers

/// 首页「讲义台」：无需登录，开箱即用。支持导入任意本地 PDF 讲义或直接体验内置沙盒课件
struct DeskView: View {
    @EnvironmentObject private var coordinator: WorkspaceCoordinator
    @State private var showPdfImporter = false
    @State private var openingDeck: SlideDeck?

    var body: some View {
        NavigationStack {
            List {
                importSection
                demoDecksSection
                if !coordinator.recentDecks.isEmpty {
                    recentSection
                }
            }
            .listStyle(.insetGrouped)
            .studioWallpaperBackground()
            .navigationTitle("讲义台")
            .navigationBarTitleDisplayMode(.large)
            .fileImporter(
                isPresented: $showPdfImporter,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    Task {
                        if let imported = await coordinator.importPdfFile(url: first) {
                            openingDeck = imported
                        }
                    }
                }
            }
            .navigationDestination(item: $openingDeck) { deck in
                ClassroomDeckView(deck: deck)
                    .environmentObject(coordinator)
                    .toolbar(.hidden, for: .tabBar)
            }
            .alert("提示", isPresented: Binding(
                get: { coordinator.statusNotice != nil },
                set: { if !$0 { coordinator.statusNotice = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(coordinator.statusNotice ?? "")
            }
        }
    }

    private var importSection: some View {
        Section {
            Button {
                showPdfImporter = true
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(StudioTheme.accent.opacity(0.14))
                        Image(systemName: "doc.badge.plus")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(StudioTheme.accent)
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(coordinator.isImporting ? "正在渲染高清讲义…" : "导入本地 PDF 课件")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("从「文件」App 选取任意 PDF，自动转为 720P+ 幻灯片")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if coordinator.isImporting {
                        ProgressView()
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 4)
            }
            .disabled(coordinator.isImporting)
        } header: {
            Text("快速开始")
        }
    }

    private var demoDecksSection: some View {
        Section {
            ForEach(coordinator.demoDecks) { deck in
                Button {
                    Task { await coordinator.openAndCacheDeck(deck) }
                    openingDeck = deck
                } label: {
                    deckRow(deck)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("内置示例课件（开箱体验 AI 精讲与 720P+）")
        }
    }

    private var recentSection: some View {
        Section {
            ForEach(coordinator.recentDecks.prefix(3)) { record in
                Button {
                    openingDeck = record.deck
                } label: {
                    deckRow(record.deck)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("最近打开")
        }
    }

    private func deckRow(_ deck: SlideDeck) -> some View {
        HStack(spacing: 12) {
            if let first = deck.pages.first {
                DeckSlideImage(url: first.imageURL, contentMode: .fill)
                    .frame(width: 72, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(deck.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(deck.sourceLabel) · 共 \(deck.pages.count) 页")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}
