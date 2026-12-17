import Foundation
import SwiftUI

@MainActor
final class WorkspaceCoordinator: ObservableObject {
    @Published var demoDecks: [SlideDeck] = []
    @Published var recentDecks: [CachedDeckRecord] = []
    @Published var isImporting = false
    @Published var statusNotice: String?

    init() {
        demoDecks = SandboxDeckFactory.buildDemoDecks()
        Task { await refreshRecentDecks() }
    }

    func refreshRecentDecks() async {
        let loaded = await DeckManifestStore.shared.fetchAll()
        recentDecks = loaded
    }

    func openAndCacheDeck(_ deck: SlideDeck) async {
        await DeckManifestStore.shared.upsert(deck: deck)
        await refreshRecentDecks()
    }

    func importPdfFile(url: URL) async -> SlideDeck? {
        isImporting = true
        defer { isImporting = false }
        do {
            let deck = try await DeckManifestStore.shared.importPdf(from: url)
            await refreshRecentDecks()
            statusNotice = "已成功导入《\(deck.title)》（共 \(deck.pages.count) 页）"
            return deck
        } catch {
            statusNotice = error.localizedDescription
            return nil
        }
    }
}
