import Foundation
import SwiftUI
import UIKit

enum PdfDocumentMaker {
    static func render(deck: SlideDeck) async throws -> URL {
        guard !deck.pages.isEmpty else {
            throw GatewayError.rejected("当前讲义无可用页面，无法生成 PDF")
        }

        var loadedImages: [UIImage] = []
        loadedImages.reserveCapacity(deck.pages.count)
        for frame in deck.pages {
            let image = try await SlideImageVault.shared.image(for: frame.imageURL)
            loadedImages.append(image)
        }

        let cleanName = deck.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = cleanName.isEmpty ? "Unseen-Deck" : cleanName
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(Int(Date().timeIntervalSince1970)).pdf")

        let canvasRect = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: canvasRect)
        try pdfRenderer.writePDF(to: outputURL) { ctx in
            for img in loadedImages {
                ctx.beginPage()
                UIColor.white.setFill()
                ctx.fill(canvasRect)
                let ratio = min(canvasRect.width / max(img.size.width, 1), canvasRect.height / max(img.size.height, 1))
                let drawW = img.size.width * ratio
                let drawH = img.size.height * ratio
                let targetRect = CGRect(
                    x: (canvasRect.width - drawW) * 0.5,
                    y: (canvasRect.height - drawH) * 0.5,
                    width: drawW,
                    height: drawH
                )
                img.draw(in: targetRect)
            }
        }

        let exportedCount = loadedImages.count
        await MainActor.run {
            TelemetryStore.shared.append(.storage, "已导出 PDF 共 \(exportedCount) 页")
        }
        return outputURL
    }
}

struct ShareActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
