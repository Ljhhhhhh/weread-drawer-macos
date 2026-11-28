import Cocoa
import SwiftUI

extension NSAppearance {
    var isDarkMode: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

/// 全局设计令牌（方案 C · 轻盈）：浮起的白卡片 + 双层柔光投影、圆体数字、
/// 湖青主色（选中 / 开关 / 已固定）+ 暖橙成就色（连续 / 打卡 / 达成）。
enum DesignTokens {
    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func dynamic(_ name: String, light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: NSColor.Name(name)) { $0.isDarkMode ? dark : light }
    }

    /// 湖青：亮 #1F8A84，暗 #3FB8B0。
    static let accent = dynamic("WeReadAccent", light: rgb(0x1F8A84), dark: rgb(0x3FB8B0))
    /// 激活状态按钮、选中行的浅底色。
    static let accentWash = dynamic("WeReadAccentWash", light: rgb(0xE3F3F1), dark: rgb(0x3FB8B0, alpha: 0.18))
    /// 暖橙：连续阅读、打卡、目标达成。
    static let warm = dynamic("WeReadWarm", light: rgb(0xE8833A), dark: rgb(0xF29A55))
    /// 抽屉底色：网页背景读取失败时的回退色。
    static let paper = dynamic("WeReadPaper", light: rgb(0xFFFFFF), dark: rgb(0x1E1F22))
    static let windowBackground = dynamic("WeReadWindow", light: rgb(0xEEF0F3), dark: rgb(0x17181B))
    static let cardFill = dynamic("WeReadCard", light: rgb(0xFFFFFF), dark: rgb(0x26272B))
    /// 卡片内的浅灰控件底（步进器、快捷键框、进度轨道）。
    static let fieldFill = dynamic("WeReadField", light: rgb(0xF2F3F5), dark: NSColor.white.withAlphaComponent(0.07))
    static let track = dynamic("WeReadTrack", light: rgb(0xEEF0F3), dark: NSColor.white.withAlphaComponent(0.08))
    static let hairline = dynamic("WeReadHairline", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.08))
    static let hoverFill = dynamic("WeReadHover", light: rgb(0xF2F3F5), dark: NSColor.white.withAlphaComponent(0.08))
    static let secondaryText = dynamic("WeReadSecondary", light: rgb(0x8A8A8E), dark: rgb(0x8E8E93))
    static let edgeStroke = dynamic("WeReadEdge", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.10))
    /// 设置分组图标色。
    static let indigo = rgb(0x5E5CE6)
    static let neutralIcon = rgb(0x8E8E93)

    static let windowRadius: CGFloat = 14
    static let cardRadius: CGFloat = 14
    static let controlRadius: CGFloat = 8
}

extension Color {
    static let brandAccent = Color(nsColor: DesignTokens.accent)
    static let brandAccentWash = Color(nsColor: DesignTokens.accentWash)
    static let brandWarm = Color(nsColor: DesignTokens.warm)
    static let brandWindow = Color(nsColor: DesignTokens.windowBackground)
    static let brandPaper = Color(nsColor: DesignTokens.paper)
    static let brandCard = Color(nsColor: DesignTokens.cardFill)
    static let brandField = Color(nsColor: DesignTokens.fieldFill)
    static let brandTrack = Color(nsColor: DesignTokens.track)
    static let brandHairline = Color(nsColor: DesignTokens.hairline)
    static let brandSecondary = Color(nsColor: DesignTokens.secondaryText)
}

/// 浮起的卡片：亮色白底 + 双层柔光投影；暗色改为 0.5pt 白描边（暗底上投影不可见）。
struct BrandCard: ViewModifier {
    var fill: Color = .brandCard
    var radius: CGFloat = DesignTokens.cardRadius
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(
            shape
                .fill(fill)
                .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.06), radius: 1, y: 1)
                .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.08), radius: 15, y: 10)
                .overlay(shape.strokeBorder(Color.white.opacity(scheme == .dark ? 0.06 : 0), lineWidth: 0.5))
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
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(Color.brandAccent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: progress)
    }
}

/// 一周打卡圆点：读过为暖橙实心并打勾，今天为暖橙空心环。
struct WeekDots: View {
    let days: [StatsDayItem]
    var size: CGFloat = 24
    var showLabels = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 4) {
                    ZStack {
                        if day.isToday && day.minutes < 1 {
                            Circle().strokeBorder(Color.brandWarm, lineWidth: 2)
                        } else if day.minutes >= 1 {
                            Circle().fill(Color.brandWarm)
                            Image(systemName: "checkmark")
                                .font(.system(size: size * 0.42, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            Circle().fill(Color.brandTrack)
                        }
                    }
                    .frame(width: size, height: size)
                    if showLabels {
                        Text(day.weekdayLabel)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.brandSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.label)\(day.minutes >= 1 ? "已阅读" : "未阅读")")
            }
        }
    }
}
