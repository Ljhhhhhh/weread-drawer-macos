import Cocoa
import SwiftUI

extension NSAppearance {
    var isDarkMode: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

/// 阅读器、设置、统计与状态菜单共用的语义颜色。
enum DesignTokens {
    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func dynamic(_ name: String, light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: NSColor.Name(name)) { $0.isDarkMode ? dark : light }
    }

    static let accent = dynamic("WeReadAccent", light: rgb(0x137362), dark: rgb(0x54D5B3))
    /// 激活状态按钮、选中行的浅底色。
    static let accentWash = dynamic("WeReadAccentWash", light: rgb(0x138569, alpha: 0.12), dark: rgb(0x54D5B3, alpha: 0.18))
    static let blue = dynamic("WeReadBlue", light: rgb(0x306BA5), dark: rgb(0x6CB6F3))
    static let switchOn = dynamic("WeReadSwitch", light: rgb(0x198873), dark: rgb(0x42B195))
    /// 阅读成就与每日目标。
    static let warm = dynamic("WeReadWarm", light: rgb(0x965611), dark: rgb(0xEAB471))
    /// 抽屉底色：网页背景读取失败时的回退色。
    static let paper = dynamic("WeReadPaper", light: rgb(0xFFFFFF), dark: rgb(0x1E1F22))
    static let windowBackground = dynamic("WeReadWindow", light: rgb(0xF4F5F3), dark: rgb(0x1B1E1D))
    static let cardFill = dynamic("WeReadCard", light: rgb(0xFAFBFC), dark: rgb(0x303747))
    static let panelFill = dynamic("WeReadPanelFill", light: .white.withAlphaComponent(0.53), dark: .white.withAlphaComponent(0.045))
    /// 卡片内的浅灰控件底（步进器、快捷键框、进度轨道）。
    static let fieldFill = dynamic("WeReadField", light: rgb(0x1E3248, alpha: 0.065), dark: NSColor.white.withAlphaComponent(0.07))
    static let track = dynamic("WeReadTrack", light: rgb(0x1E3248, alpha: 0.12), dark: NSColor.white.withAlphaComponent(0.115))
    static let hairline = dynamic("WeReadHairline", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.115))
    static let hoverFill = dynamic("WeReadHover", light: rgb(0x1E3248, alpha: 0.065), dark: NSColor.white.withAlphaComponent(0.115))
    static let secondaryText = dynamic("WeReadSecondary", light: rgb(0x505C6B), dark: rgb(0xC3C7D0))
    static let edgeStroke = dynamic("WeReadEdge", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.10))
    static let windowRadius: CGFloat = 14
    static let cardRadius: CGFloat = 10
    static let controlRadius: CGFloat = 12
}

extension Color {
    static let brandAccent = Color(nsColor: DesignTokens.accent)
    static let brandAccentWash = Color(nsColor: DesignTokens.accentWash)
    static let brandBlue = Color(nsColor: DesignTokens.blue)
    static let brandWarm = Color(nsColor: DesignTokens.warm)
    static let brandWindow = Color(nsColor: DesignTokens.windowBackground)
    static let brandPaper = Color(nsColor: DesignTokens.paper)
    static let brandCard = Color(nsColor: DesignTokens.panelFill)
    static let brandField = Color(nsColor: DesignTokens.fieldFill)
    static let brandTrack = Color(nsColor: DesignTokens.track)
    static let brandHairline = Color(nsColor: DesignTokens.hairline)
    static let brandSecondary = Color(nsColor: DesignTokens.secondaryText)
}

/// 明暗模式共用轻描边，避免多层投影。
struct BrandCard: ViewModifier {
    var fill: Color = .brandCard
    var radius: CGFloat = DesignTokens.cardRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(
            shape
                .fill(fill)
                .overlay(shape.strokeBorder(Color.brandHairline, lineWidth: 0.5))
        )
    }
}

extension View {
    func brandCard(fill: Color = .brandCard, radius: CGFloat = DesignTokens.cardRadius) -> some View {
        modifier(BrandCard(fill: fill, radius: radius))
    }
}

/// 圆体数字字体（SF Pro Rounded）。
extension Font {
    static func rounded(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// 今日目标进度环。
struct GoalRing: View {
    let progress: Double
    var lineWidth: CGFloat = 10
    var body: some View {
        ZStack {
            Circle().stroke(Color.brandTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(progress, 1)))
                .stroke(progress >= 1 ? Color.brandWarm : Color.brandAccent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.2), value: progress)
    }
}
