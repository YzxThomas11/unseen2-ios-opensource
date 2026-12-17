import SwiftUI
import UIKit

/// 应用外观模式：支持跟随系统、白天模式、黑夜模式
enum AppColorSchemePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "白天模式"
        case .dark: return "黑夜模式"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// 全局外观管理器：持久化深浅色切换与自定义背景图
@MainActor
final class AppearanceManager: ObservableObject {
    static let shared = AppearanceManager()

    @Published var colorSchemePreference: AppColorSchemePreference {
        didSet {
            defaults.set(colorSchemePreference.rawValue, forKey: schemeKey)
        }
    }

    @Published var backgroundDimOpacity: Double {
        didSet {
            defaults.set(backgroundDimOpacity, forKey: dimKey)
        }
    }

    @Published private(set) var customBackgroundImage: UIImage?

    var hasCustomBackground: Bool { customBackgroundImage != nil }

    private let defaults = UserDefaults.standard
    private let schemeKey = "unseen_appearance_scheme_v1"
    private let dimKey = "unseen_appearance_bg_dim_v1"

    private init() {
        let rawScheme = defaults.string(forKey: schemeKey) ?? AppColorSchemePreference.system.rawValue
        self.colorSchemePreference = AppColorSchemePreference(rawValue: rawScheme) ?? .system
        let savedDim = defaults.object(forKey: dimKey) as? Double
        self.backgroundDimOpacity = savedDim ?? 0.42
        self.customBackgroundImage = Self.loadSavedBackground()
    }

    func setCustomBackground(data: Data) {
        guard let raw = UIImage(data: data) else { return }
        let resized = Self.downscaleIfNeeded(raw, maxEdge: 2048)
        guard let jpeg = resized.jpegData(compressionQuality: 0.84) else { return }
        let fileURL = Self.backgroundFileURL()
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? jpeg.write(to: fileURL, options: .atomic)
        customBackgroundImage = resized
    }

    func clearCustomBackground() {
        customBackgroundImage = nil
        try? FileManager.default.removeItem(at: Self.backgroundFileURL())
    }

    private static func backgroundFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("UnseenStudio", isDirectory: true)
            .appendingPathComponent("custom_wallpaper.jpg")
    }

    private static func loadSavedBackground() -> UIImage? {
        let url = backgroundFileURL()
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private static func downscaleIfNeeded(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return image }
        let scale = maxEdge / longest
        let target = CGSize(width: round(size.width * scale), height: round(size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// 为主界面提供自适应深浅色蒙层的自定义背景图修饰器
struct StudioWallpaperModifier: ViewModifier {
    @ObservedObject private var appearance = AppearanceManager.shared
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(appearance.hasCustomBackground ? .hidden : .automatic)
            .background {
                if let uiImage = appearance.customBackgroundImage {
                    ZStack {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .ignoresSafeArea()

                        let scrimColor = (systemScheme == .dark ? Color.black : Color.white)
                            .opacity(appearance.backgroundDimOpacity)
                        scrimColor.ignoresSafeArea()
                    }
                }
            }
    }
}

extension View {
    func studioWallpaperBackground() -> some View {
        modifier(StudioWallpaperModifier())
    }
}
