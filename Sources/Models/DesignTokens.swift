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

    static let accent = dynamic("WeReadAccent", light: rgb(0x216B61), dark: rgb(0x83C7B5))
    /// 激活状态按钮、选中行的浅底色。
    static let accentWash = dynamic("WeReadAccentWash", light: rgb(0xE7F1ED), dark: rgb(0x83C7B5, alpha: 0.18))
    /// 仅用于达成目标。
    static let warm = dynamic("WeReadWarm", light: rgb(0x98632F), dark: rgb(0xE4B479))
    /// 抽屉底色：网页背景读取失败时的回退色。
    static let paper = dynamic("WeReadPaper", light: rgb(0xFFFFFF), dark: rgb(0x1E1F22))
    static let windowBackground = dynamic("WeReadWindow", light: rgb(0xF4F5F3), dark: rgb(0x1B1E1D))
    static let cardFill = dynamic("WeReadCard", light: rgb(0xFFFFFF), dark: rgb(0x252927))
    /// 卡片内的浅灰控件底（步进器、快捷键框、进度轨道）。
    static let fieldFill = dynamic("WeReadField", light: rgb(0xF1F3F1), dark: NSColor.white.withAlphaComponent(0.07))
    static let track = dynamic("WeReadTrack", light: rgb(0xE4E9E6), dark: NSColor.white.withAlphaComponent(0.08))
    static let hairline = dynamic("WeReadHairline", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.08))
    static let hoverFill = dynamic("WeReadHover", light: rgb(0xF1F3F1), dark: NSColor.white.withAlphaComponent(0.08))
    static let secondaryText = dynamic("WeReadSecondary", light: rgb(0x636D69), dark: rgb(0xA4AEA9))
    static let edgeStroke = dynamic("WeReadEdge", light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.10))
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

/// 近七天阅读记录，满一分钟点亮。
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
                            Circle().strokeBorder(Color.brandAccent, lineWidth: 1.5)
                        } else if day.minutes >= 1 {
                            Circle().fill(Color.brandAccentWash)
                            Image(systemName: "checkmark")
                                .font(.system(size: size * 0.42, weight: .bold))
                                .foregroundStyle(Color.brandAccent)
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
