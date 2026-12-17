import SwiftUI
import UIKit
import Vision

/// 开源版 AI 伴学助手（BYOK 模式）：
/// - 顶部小窗口预览当前页 PPT 原图（点击可放大）
/// - 支持自由提问 + 点击「确定」直连用户自己的 DeepSeek / OpenAI 兼容 API
/// - 支持一键「知识点精讲与外文翻译」（纯学习辅助）
struct SlideAiSolverSheet: View {
    let slideNumber: Int
    let slideImageURL: String

    @Environment(\.dismiss) private var dismiss

    @State private var userQuestion = ""
    @State private var slidePreviewImage: UIImage?
    @State private var showZoomedPreview = false
    @State private var isLoading = false
    @State private var statusText = ""
    @State private var errorMessage: String?
    @State private var answer: CloudAiAnswer?

    var body: some View {
        NavigationStack {
            List {
                slidePreviewSection
                questionInputSection
                if isLoading || errorMessage != nil || answer != nil {
                    resultSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("第 \(slideNumber) 页 AI 伴学")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                if let img = try? await SlideImageVault.shared.image(for: slideImageURL) {
                    await MainActor.run { slidePreviewImage = img }
                }
            }
            .sheet(isPresented: $showZoomedPreview) {
                if let slidePreviewImage {
                    NavigationStack {
                        Image(uiImage: slidePreviewImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.black)
                            .navigationTitle("第 \(slideNumber) 页原图")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button("关闭") { showZoomedPreview = false }
                                }
                            }
                    }
                }
            }
        }
    }

    private var slidePreviewSection: some View {
        Section {
            if let slidePreviewImage {
                Button {
                    showZoomedPreview = true
                } label: {
                    Image(uiImage: slidePreviewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载本页画面…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            }
        } header: {
            Text("本页 PPT 预览（点击可放大）")
        }
    }

    private var questionInputSection: some View {
        Section {
            TextField("输入你想针对本页内容提出的问题…", text: $userQuestion, axis: .vertical)
                .lineLimit(2...5)

            Button {
                Task { await askAi(mode: "answer", customPrompt: userQuestion) }
            } label: {
                HStack {
                    Spacer()
                    Text(isLoading ? "正在请求…" : "确定")
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isLoading)

            Button {
                Task { await askAi(mode: "lecture", customPrompt: "") }
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Text("一键知识点精讲与外文翻译")
                        .fontWeight(.medium)
                    Spacer()
                }
            }
            .disabled(isLoading)
        } header: {
            Text("提问方式（BYOK 自带 Key 直连）")
        }
    }

    private var resultSection: some View {
        Section {
            if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(StudioTheme.destructive)
                    .padding(.vertical, 4)
            } else if let answer {
                VStack(alignment: .leading, spacing: 10) {
                    Text(answer.mode == "lecture" ? "知识点精讲与翻译" : "AI 解答")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(answer.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(StudioTheme.accent)
                        .textSelection(.enabled)

                    if !answer.explain.isEmpty {
                        Divider()
                        Text(answer.explain)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("解析结果")
        }
    }

    private func askAi(mode: String, customPrompt: String) async {
        await MainActor.run {
            isLoading = true
            errorMessage = nil
            statusText = mode == "lecture" ? "正在端侧 OCR 识字并请求精讲翻译…" : "正在分析本页内容并请求大模型…"
        }

        do {
            let image = if let cached = slidePreviewImage { cached } else { try await SlideImageVault.shared.image(for: slideImageURL) }
            await MainActor.run {
                if slidePreviewImage == nil { slidePreviewImage = image }
            }
            let ocrText = (try? await recognizeSlideText(image: image)) ?? ""
            let trimmedPrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !ocrText.isEmpty || !trimmedPrompt.isEmpty else {
                await MainActor.run {
                    isLoading = false
                    errorMessage = "未从当前页识别到文字，请在上方输入你的问题后点击确定。"
                }
                return
            }

            let res = try await CloudCompanionClient.shared.askAiDirect(
                slideText: ocrText,
                mode: mode,
                userPrompt: trimmedPrompt
            )
            await MainActor.run {
                isLoading = false
                answer = res
            }
        } catch {
            await MainActor.run {
                isLoading = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func recognizeSlideText(image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else {
            throw GatewayError.rejected("无法读取当前幻灯片图像")
        }
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            let lines = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return lines.joined(separator: "\n")
        }.value
    }
}
