import PhotosUI
import SwiftUI

/// 分区打包设置页面：账号昵称 / 外观与 AI (BYOK) / 缓存与开源协议
struct WorkbenchView: View {
    @EnvironmentObject private var coordinator: WorkspaceCoordinator
    @ObservedObject private var appearance = AppearanceManager.shared
    @ObservedObject private var client = CloudCompanionClient.shared

    @State private var selectedWallpaperItem: PhotosPickerItem?
    @State private var showClearCacheConfirm = false
    @State private var cacheSizeLabel = "计算中"
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            List {
                profileSection
                appearanceAndAiSection
                maintenanceSection
                licenseSection
            }
            .listStyle(.insetGrouped)
            .studioWallpaperBackground()
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .task { await measureDiskUsage() }
            .onChange(of: selectedWallpaperItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run {
                            appearance.setCustomBackground(data: data)
                            alertMessage = "已更新自定义背景图"
                        }
                    }
                    await MainActor.run { selectedWallpaperItem = nil }
                }
            }
            .confirmationDialog("清理本地缓存", isPresented: $showClearCacheConfirm, titleVisibility: .visible) {
                Button("清空所有讲义与图片缓存", role: .destructive) {
                    Task {
                        await SlideImageVault.shared.clearAll()
                        await DeckManifestStore.shared.purgeAll()
                        await coordinator.refreshRecentDecks()
                        await measureDiskUsage()
                        alertMessage = "本地讲义索引与图片缓存已清空"
                    }
                }
                Button("取消", role: .cancel) {}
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
    }

    private var profileSection: some View {
        Section("学习档案") {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(StudioTheme.accent.opacity(0.14))
                    Text(String(client.userNickname.prefix(1)))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(StudioTheme.accent)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    TextField("设置社区显示昵称", text: $client.userNickname)
                        .font(.headline)
                    Text("纯本地保存，不经过任何第三方服务器")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var appearanceAndAiSection: some View {
        Section("外观与 AI 服务") {
            NavigationLink {
                AppearanceSettingsView(
                    selectedWallpaperItem: $selectedWallpaperItem,
                    onClearedBackground: { alertMessage = "已恢复默认纯色背景" }
                )
            } label: {
                LabeledContent {
                    Text(appearance.hasCustomBackground ? "\(appearance.colorSchemePreference.label) · 已设壁纸" : appearance.colorSchemePreference.label)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } label: {
                    HStack(spacing: 12) {
                        SystemSettingIcon(symbol: "circle.lefthalf.filled", tint: Color(uiColor: .systemIndigo))
                        Text("外观与背景")
                            .foregroundStyle(.primary)
                    }
                }
            }

            NavigationLink {
                ByokAiSettingsView()
            } label: {
                LabeledContent {
                    Text(client.isAiConfigured ? "已配置 Key" : "未配置")
                        .foregroundStyle(client.isAiConfigured ? StudioTheme.positive : .secondary)
                } label: {
                    HStack(spacing: 12) {
                        SystemSettingIcon(symbol: "key.fill", tint: StudioTheme.accent)
                        Text("AI 伴学配置 (BYOK)")
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var maintenanceSection: some View {
        Section("存储与维护") {
            Button {
                showClearCacheConfirm = true
            } label: {
                LabeledContent {
                    Text(cacheSizeLabel)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } label: {
                    HStack(spacing: 12) {
                        SystemSettingIcon(symbol: "internaldrive", tint: StudioTheme.warning)
                        Text("清理本地缓存")
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var licenseSection: some View {
        Section {
            NavigationLink {
                GplLicenseView()
            } label: {
                LabeledContent("开源协议") {
                    Text("GNU GPL v3.0")
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent("版本") {
                Text("1.0.0-beta（内测开源版）")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Unseen 2 内测版依据 GNU GPL v3.0 强传染性协议开源：任何修改或分发衍生版本均须以同协议公开全部源码。")
        }
    }

    private func measureDiskUsage() async {
        let bytes = await SlideImageVault.shared.diskSizeBytes()
        let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        await MainActor.run { cacheSizeLabel = formatted }
    }
}

private struct ByokAiSettingsView: View {
    @ObservedObject private var client = CloudCompanionClient.shared

    var body: some View {
        Form {
            Section {
                TextField("API Base URL", text: $client.aiBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("模型名称（如 deepseek-chat）", text: $client.aiModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("填入你自己的 API Key (sk-...)", text: $client.aiApiKey)
            } header: {
                Text("自带 API Key 直连（BYOK）")
            } footer: {
                Text("你的 API Key 仅保存在本机，手机端 OCR 识别课件后直接向上述接口发起请求，不经过任何作者服务器。")
            }
        }
        .navigationTitle("AI 伴学配置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AppearanceSettingsView: View {
    @Binding var selectedWallpaperItem: PhotosPickerItem?
    let onClearedBackground: () -> Void
    @ObservedObject private var appearance = AppearanceManager.shared

    var body: some View {
        List {
            Section("主题外观") {
                Picker("外观模式", selection: $appearance.colorSchemePreference) {
                    ForEach(AppColorSchemePreference.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }
            Section("背景壁纸") {
                PhotosPicker(selection: $selectedWallpaperItem, matching: .images) {
                    LabeledContent("自定义背景图") {
                        Text(appearance.hasCustomBackground ? "更换图片" : "选择图片")
                            .foregroundStyle(StudioTheme.accent)
                    }
                }
                if appearance.hasCustomBackground {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景遮罩浓度")
                            Spacer()
                            Text("\(Int(appearance.backgroundDimOpacity * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $appearance.backgroundDimOpacity, in: 0.10...0.85, step: 0.05)
                    }
                    Button("恢复默认纯色背景", role: .destructive) {
                        appearance.clearCustomBackground()
                        onClearedBackground()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .studioWallpaperBackground()
        .navigationTitle("外观与背景")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GplLicenseView: View {
    var body: some View {
        ScrollView {
            Text("""
GNU GENERAL PUBLIC LICENSE (Version 3)

1. 自由运行、学习、修改与再分发本软件全部源代码。
2. 强传染性条款（Strong Copyleft）：任何个人或组织基于本项目代码进行修改、二次开发或打包分发（含二进制 IPA/App 分发），必须同样采用 GNU GPL v3.0 协议向接收者公开完整源代码。
3. 本开源版本不包含任何第三方商业教学平台的私有接口，所有 AI 调用均由用户自行配置 API Key（BYOK）端侧直连完成。
""")
                .font(.footnote)
                .padding(18)
        }
        .navigationTitle("GNU GPL v3.0")
        .navigationBarTitleDisplayMode(.inline)
    }
}
