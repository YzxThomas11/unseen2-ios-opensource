import SwiftUI
import UIKit

/// Apple HIG 原生语义视觉令牌：完全跟随系统浅色与纯黑 OLED 深色模式，杜绝硬描边与 AI 模板装饰
enum StudioTheme {
    static let groupedBackground = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let tertiarySurface = Color(uiColor: .tertiarySystemGroupedBackground)
    static let hairline = Color(uiColor: .separator)

    static let accent = Color(uiColor: .systemBlue)
    static let positive = Color(uiColor: .systemGreen)
    static let warning = Color(uiColor: .systemOrange)
    static let destructive = Color(uiColor: .systemRed)
    static let secondaryTint = Color(uiColor: .systemIndigo)

    static let classroomBar = Color(red: 0.08, green: 0.08, blue: 0.09)
    static let classroomControlFill = Color.white.opacity(0.14)
    static let classroomHairline = Color.white.opacity(0.12)
}

/// 仿 Apple 系统设置 `28x28pt` 实色分类微标（仅用于设置页分类行，拒绝半透明 AI 图标底盒）
struct SystemSettingIcon: View {
    let symbol: String
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(tint)
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
