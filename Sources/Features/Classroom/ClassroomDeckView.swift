import SwiftUI
import UIKit

/// 极简暗房阅读台：720P+ 超清切换、双指无损缩放、缩略图目录、整份 PDF 导出与同屏 AI 伴学
struct ClassroomDeckView: View {
    let deck: SlideDeck

    @Environment(\.dismiss) private var dismiss
    @State private var pageIndex = 0
    @State private var showControls = true
    @State private var hdEnhanceEnabled = false
    @State private var showGridModal = false
    @State private var showAiSolverModal = false
    @State private var exportURL: URL?
    @State private var showExportSheet = false
    @State private var isExportingPDF = false
    @State private var alertMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if showControls {
                topBar
            }

            ZStack {
                Color.black
                if !deck.pages.isEmpty {
                    DeckPagerView(
                        urls: hdEnhanceEnabled ? deck.pages.map { Self.upgradeToHdUrl($0.imageURL) } : deck.pages.map(\.imageURL),
                        currentIndex: $pageIndex,
                        onSingleTap: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showControls {
                bottomBar
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .sheet(isPresented: $showGridModal) {
            DeckGridModal(deck: deck, currentPage: $pageIndex)
        }
        .sheet(isPresented: $showAiSolverModal) {
            if let current = deck.pages[safe: pageIndex] {
                SlideAiSolverSheet(
                    slideNumber: pageIndex + 1,
                    slideImageURL: hdEnhanceEnabled ? Self.upgradeToHdUrl(current.imageURL) : current.imageURL
                )
            }
        }
        .sheet(isPresented: $showExportSheet) {
            if let exportURL {
                ShareActivitySheet(items: [exportURL])
            }
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").fontWeight(.semibold)
                    Text("返回")
                }
                .foregroundStyle(.white)
            }

            Text(deck.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer()

            Button {
                hdEnhanceEnabled.toggle()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                alertMessage = hdEnhanceEnabled ? "已开启超高清 720P+ 画质增强" : "已切回标准画质"
            } label: {
                Text(hdEnhanceEnabled ? "720P+" : "超清")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(hdEnhanceEnabled ? .black : .white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(hdEnhanceEnabled ? Color.yellow : Color.white.opacity(0.18), in: Capsule())
            }

            Button {
                exportDeckAsPDF()
            } label: {
                if isExportingPDF {
                    ProgressView().tint(.white).controlSize(.small)
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.white)
                }
            }
            .disabled(isExportingPDF)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(white: 0.08))
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if deck.pages.count > 1 {
                Slider(
                    value: Binding(
                        get: { Double(pageIndex) },
                        set: { pageIndex = min(max(0, Int($0.rounded())), deck.pages.count - 1) }
                    ),
                    in: 0...Double(deck.pages.count - 1),
                    step: 1
                )
                .tint(StudioTheme.accent)
            }

            HStack(spacing: 12) {
                Button {
                    if pageIndex > 0 { pageIndex -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 38)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                .disabled(pageIndex == 0)

                Button {
                    showGridModal = true
                } label: {
                    Label("\(pageIndex + 1)/\(max(1, deck.pages.count)) 目录", systemImage: "square.grid.2x2")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    showAiSolverModal = true
                } label: {
                    Label("AI 伴学", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(StudioTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    if pageIndex + 1 < deck.pages.count { pageIndex += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 44, height: 38)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                .disabled(pageIndex + 1 >= deck.pages.count)
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(white: 0.08))
    }

    private func exportDeckAsPDF() {
        guard !isExportingPDF else { return }
        isExportingPDF = true
        Task {
            do {
                let url = try await PdfDocumentMaker.render(deck: deck)
                await MainActor.run {
                    isExportingPDF = false
                    exportURL = url
                    showExportSheet = true
                }
            } catch {
                await MainActor.run {
                    isExportingPDF = false
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    private static func upgradeToHdUrl(_ raw: String) -> String {
        var result = raw
        let patterns = [
            (#"(\?|&)x-oss-process=image/resize,[^&]+"#, ""),
            (#"_w\d{3,4}"#, "_w1440"),
            (#"w=\d{3,4}"#, "w=1440"),
            (#"480p"#, "720p")
        ]
        for (pattern, repl) in patterns {
            result = result.replacingOccurrences(of: pattern, with: repl, options: .regularExpression)
        }
        return result
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
