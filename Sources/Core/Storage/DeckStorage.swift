import CryptoKit
import Foundation
import PDFKit
import UIKit

/// 课件图片本地缓存器（支持本地文件与 HTTPS 图片，零硬编码私有域名）
actor SlideImageVault {
    static let shared = SlideImageVault()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let cacheDir: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDir = base.appendingPathComponent("UnseenSlideImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        memoryCache.countLimit = 80
    }

    func image(for urlString: String) async throws -> UIImage {
        if let cached = memoryCache.object(forKey: urlString as NSString) {
            return cached
        }

        if urlString.hasPrefix("file://"), let fileURL = URL(string: urlString),
           let data = try? Data(contentsOf: fileURL),
           let img = UIImage(data: data) {
            memoryCache.setObject(img, forKey: urlString as NSString)
            return img
        }

        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw GatewayError.rejected("无效的幻灯片地址")
        }

        let diskFile = cacheDir.appendingPathComponent(sha256Hex(urlString) + ".img")
        if let diskData = try? Data(contentsOf: diskFile),
           let img = UIImage(data: diskData) {
            memoryCache.setObject(img, forKey: urlString as NSString)
            return img
        }

        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw GatewayError.rejected("图片加载失败 (HTTP \(http.statusCode))")
        }
        guard let img = UIImage(data: data) else {
            throw GatewayError.rejected("无法解码图片数据")
        }
        try? data.write(to: diskFile, options: .atomic)
        memoryCache.setObject(img, forKey: urlString as NSString)
        return img
    }

    func diskSizeBytes() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { acc, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc + Int64(size)
        }
    }

    func clearAll() {
        memoryCache.removeAllObjects()
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)) ?? []
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    func warmUp(_ urls: [String]) async {
        await withTaskGroup(of: Void.self) { group in
            for url in urls.prefix(8) {
                group.addTask {
                    _ = try? await self.image(for: url)
                }
            }
        }
    }

    private func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 讲义 12 小时离线缓存索引 + 本地 PDF 导入渲染器
actor DeckManifestStore {
    static let shared = DeckManifestStore()

    private let manifestURL: URL
    private let importedDir: URL
    private let maxDecks = 8
    private let ttlSeconds: TimeInterval = 12 * 3600

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        manifestURL = docs.appendingPathComponent("unseen_open_decks.json")
        importedDir = docs.appendingPathComponent("ImportedSlides", isDirectory: true)
        try? FileManager.default.createDirectory(at: importedDir, withIntermediateDirectories: true)
    }

    func fetchAll() -> [CachedDeckRecord] {
        loadPruned()
    }

    func upsert(deck: SlideDeck) {
        var list = loadPruned().filter { $0.deck.id != deck.id }
        list.insert(CachedDeckRecord(deck: deck, savedAt: Date()), at: 0)
        if list.count > maxDecks {
            list = Array(list.prefix(maxDecks))
        }
        save(list)
    }

    func remove(deckId: String) {
        let next = loadPruned().filter { $0.deck.id != deckId }
        save(next)
    }

    func purgeAll() {
        try? FileManager.default.removeItem(at: manifestURL)
        try? FileManager.default.removeItem(at: importedDir)
        try? FileManager.default.createDirectory(at: importedDir, withIntermediateDirectories: true)
    }

    /// 从用户选取的本地 PDF 文件导入并逐页渲染为 720P+ 高清幻灯片
    func importPdf(from sourceURL: URL) throws -> SlideDeck {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        guard let pdf = PDFDocument(url: sourceURL), pdf.pageCount > 0 else {
            throw GatewayError.rejected("无法读取该 PDF 文件或页数为 0")
        }

        let deckId = "pdf-" + UUID().uuidString.prefix(8).lowercased()
        let deckFolder = importedDir.appendingPathComponent(deckId, isDirectory: true)
        try FileManager.default.createDirectory(at: deckFolder, withIntermediateDirectories: true)

        let pageLimit = min(pdf.pageCount, 80)
        var pages: [SlidePage] = []
        for idx in 0..<pageLimit {
            guard let page = pdf.page(at: idx) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let targetWidth: CGFloat = 1440
            let scale = max(1.0, targetWidth / max(1, bounds.width))
            let renderSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)

            let renderer = UIGraphicsImageRenderer(size: renderSize)
            let img = renderer.image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: renderSize))
                ctx.cgContext.translateBy(x: 0, y: renderSize.height)
                ctx.cgContext.scaleBy(x: scale, y: -scale)
                page.draw(with: .mediaBox, to: ctx.cgContext)
            }
            let fileURL = deckFolder.appendingPathComponent("page_\(idx).png")
            if let data = img.pngData() {
                try data.write(to: fileURL, options: .atomic)
                pages.append(SlidePage(id: "\(deckId)-\(idx)", index: idx, imageURL: fileURL.absoluteString))
            }
        }

        guard !pages.isEmpty else {
            throw GatewayError.rejected("PDF 页面渲染失败")
        }
        let title = sourceURL.deletingPathExtension().lastPathComponent
        let deck = SlideDeck(id: deckId, title: title, sourceLabel: "本地 PDF", pages: pages)
        upsert(deck: deck)
        return deck
    }

    private func loadPruned() -> [CachedDeckRecord] {
        guard let data = try? Data(contentsOf: manifestURL),
              let records = try? JSONDecoder().decode([CachedDeckRecord].self, from: data) else {
            return []
        }
        let now = Date()
        return records
            .filter { now.timeIntervalSince($0.savedAt) <= ttlSeconds }
            .sorted { $0.savedAt > $1.savedAt }
    }

    private func save(_ records: [CachedDeckRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }
}
