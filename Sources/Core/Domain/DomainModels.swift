import Foundation
import UIKit

enum GatewayError: LocalizedError {
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .rejected(let msg): return msg
        }
    }
}

/// 幻灯片单页模型（通用开源协议适配器输出）
struct SlidePage: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let index: Int
    let imageURL: String
}

/// 课件整套模型
struct SlideDeck: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let sourceLabel: String
    let pages: [SlidePage]
}

/// 讲义库 12 小时离线缓存记录
struct CachedDeckRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { deck.id }
    let deck: SlideDeck
    let savedAt: Date
}

/// 沙盒演示课件工厂：纯本地 CoreGraphics 绘制高清教学幻灯片，开箱即用
enum SandboxDeckFactory {
    static func buildDemoDecks() -> [SlideDeck] {
        let specs: [(id: String, title: String, tag: String, slides: [(heading: String, body: String)])] = [
            (
                id: "demo-network-tcp",
                title: "计算机网络 · TCP 拥塞控制与可靠传输",
                tag: "示例课件",
                slides: [
                    ("第 1 页 · 课程导论", "TCP（传输控制协议）是面向连接的可靠字节流协议。\n\n核心机制：\n1. 三次握手建立连接，四次挥手释放连接\n2. 滑动窗口实现流量控制（Flow Control）\n3. 拥塞窗口（cwnd）自适应网络负载"),
                    ("第 2 页 · 拥塞控制四阶段", "慢开始（Slow Start）：cwnd 从 1 MSS 指数增长至 ssthresh。\n拥塞避免（Congestion Avoidance）：超过 ssthresh 后线性 +1 增长。\n快重传（Fast Retransmit）：连续收到 3 个冗余 ACK 立即重传。\n快恢复（Fast Recovery）：ssthresh 减半，cwnd 从新 ssthresh 起步。"),
                    ("第 3 页 · 随堂思考与概念辨析", "思考题：下列关于 TCP 与 UDP 的说法中，哪一项是正确的？\n\nA. TCP 是无连接的传输层协议，不保证数据按序到达\nB. UDP 提供可靠传输和拥塞控制机制\nC. TCP 通过三次握手建立连接，并支持流量控制与重传\nD. HTTP/1.1 默认基于 UDP 协议传输网页数据")
                ]
            ),
            (
                id: "demo-os-mmu",
                title: "现代操作系统 · 虚拟内存与页表映射",
                tag: "示例课件",
                slides: [
                    ("第 1 页 · 虚拟地址空间", "每个进程拥有独立的虚拟地址空间，解决物理内存碎片与进程隔离问题。\n\n核心组件：\n• 页表（Page Table）：记录虚拟页号（VPN）到物理页框号（PFN）的映射\n• TLB 快表：高速缓存近期访问的页表项"),
                    ("第 2 页 · 硬件地址翻译单元", "思考题：在现代操作系统中，以下哪项硬件/结构负责将虚拟地址转换为物理地址？\n\nA. DMA 控制器\nB. 内存管理单元（MMU）\nC. 中断向量表（IVT）\nD. 进程控制块（PCB）")
                ]
            ),
            (
                id: "demo-english-transformer",
                title: "前沿文献精读 · Attention Is All You Need",
                tag: "英文文献",
                slides: [
                    ("Scaled Dot-Product Attention", "An attention function can be described as mapping a query and a set of key-value pairs to an output, where the query, keys, values, and output are all vectors.\n\nThe output is computed as a weighted sum of the values, where the weight assigned to each value is computed by a compatibility function of the query with the corresponding key."),
                    ("Multi-Head Attention Advantage", "Multi-head attention allows the model to jointly attend to information from different representation subspaces at different positions.\n\nWith a single attention head, averaging inhibits this. We employ h = 8 parallel attention layers, or heads.")
                ]
            )
        ]

        return specs.map { spec in
            let pages = spec.slides.enumerated().map { idx, slide in
                let fileURL = renderSlidePngIfNeeded(deckId: spec.id, pageIndex: idx, heading: slide.heading, body: slide.body)
                return SlidePage(id: "\(spec.id)-\(idx)", index: idx, imageURL: fileURL.absoluteString)
            }
            return SlideDeck(id: spec.id, title: spec.title, sourceLabel: spec.tag, pages: pages)
        }
    }

    private static func renderSlidePngIfNeeded(deckId: String, pageIndex: Int, heading: String, body: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UnseenSandboxSlides", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("\(deckId)_\(pageIndex).png")
        if FileManager.default.fileExists(atPath: target.path) {
            return target
        }

        let size = CGSize(width: 1280, height: 720)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            UIColor(red: 0.98, green: 0.985, blue: 0.995, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            UIColor(red: 0.12, green: 0.42, blue: 0.92, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 14))

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 40, weight: .bold),
                .foregroundColor: UIColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 1)
            ]
            (heading as NSString).draw(in: CGRect(x: 72, y: 64, width: 1136, height: 64), withAttributes: titleAttr)

            let lineRect = CGRect(x: 72, y: 138, width: 1136, height: 2)
            UIColor(red: 0.85, green: 0.88, blue: 0.94, alpha: 1).setFill()
            ctx.fill(lineRect)

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 12
            let bodyAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .regular),
                .foregroundColor: UIColor(red: 0.18, green: 0.22, blue: 0.30, alpha: 1),
                .paragraphStyle: paragraph
            ]
            (body as NSString).draw(in: CGRect(x: 72, y: 176, width: 1136, height: 480), withAttributes: bodyAttr)

            let footerAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                .foregroundColor: UIColor(red: 0.50, green: 0.55, blue: 0.65, alpha: 1)
            ]
            ("Unseen 2 Open-Source Edition · 720P Native Render" as NSString)
                .draw(at: CGPoint(x: 72, y: 668), withAttributes: footerAttr)
        }
        if let data = img.pngData() {
            try? data.write(to: target, options: .atomic)
        }
        return target
    }
}
