import Cocoa

/// 状态栏菜单顶部的阅读摘要，点击打开统计。
final class StatsMenuSummaryView: NSView {
    static let size = NSSize(width: 310, height: 72)
    private static let background = DesignTokens.dynamic(
        "WeReadMenuSummary", light: DesignTokens.rgb(0xFAF4EE), dark: DesignTokens.rgb(0x342A24)
    )
    private static let hoverBackground = DesignTokens.dynamic(
        "WeReadMenuSummaryHover", light: DesignTokens.rgb(0xF8EDE2), dark: DesignTokens.rgb(0x403126)
    )
    var onClick: (() -> Void)?
    private(set) var stats: ReadingStatsSnapshot?
    private var isHovering = false
    private var hoverArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        toolTip = "打开阅读统计"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(stats: ReadingStatsSnapshot) {
        self.stats = stats
        setAccessibilityLabel("今日阅读 \(stats.todayMinutes) / \(stats.goalMinutes) 分钟，连续阅读 \(stats.streakDays) 天。打开阅读统计")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        (isHovering ? Self.hoverBackground : Self.background).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()

        let stats = self.stats
        let progress = min(max(stats?.todayProgress ?? 0, 0), 1)
        // 目标环
        let ringRect = NSRect(x: 17, y: bounds.midY - 21, width: 42, height: 42)
        let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
        let radius = ringRect.width / 2 - 2.5
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = 5
        DesignTokens.track.setStroke()
        track.stroke()
        if progress > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * progress, clockwise: true)
            arc.lineWidth = 5
            arc.lineCapStyle = .round
            DesignTokens.warm.setStroke()
            arc.stroke()
        }
        let minutesText = "\(stats?.todayMinutes ?? 0)" as NSString
        let ringFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold).rounded
        let ringAttrs: [NSAttributedString.Key: Any] = [.font: ringFont, .foregroundColor: NSColor.labelColor]
        let ringSize = minutesText.size(withAttributes: ringAttrs)
        minutesText.draw(at: NSPoint(x: center.x - ringSize.width / 2, y: center.y - ringSize.height / 2), withAttributes: ringAttrs)

        // 文本
        let textX = ringRect.maxX + 13
        let title = "今日 \(stats?.todayMinutes ?? 0) / \(stats?.goalMinutes ?? 30) 分钟" as NSString
        let streak = "连续 \(stats?.streakDays ?? 0) 天" as NSString
        let warmText = effectiveAppearance.isDarkMode ? DesignTokens.warm : DesignTokens.rgb(0xA74E18)
        let streakAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: warmText]
        let streakSize = streak.size(withAttributes: streakAttrs)
        let streakX = bounds.maxX - 17 - streakSize.width
        streak.draw(at: NSPoint(x: streakX, y: bounds.midY + 7), withAttributes: streakAttrs)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        title.draw(in: NSRect(x: textX, y: bounds.midY + 5, width: max(0, streakX - textX - 8), height: 18), withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ])

        // 一周打卡圆点
        let days = Array((stats?.recentDays ?? []).suffix(7))
        let dot: CGFloat = 11
        for (index, day) in days.enumerated() {
            let rect = NSRect(x: textX + CGFloat(index) * (dot + 6), y: bounds.midY - 16, width: dot, height: dot)
            let path = NSBezierPath(ovalIn: rect)
            if day.minutes >= 1 {
                DesignTokens.warm.setFill()
                path.fill()
            } else if day.isToday {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                DesignTokens.warm.setStroke()
                ring.stroke()
            } else {
                DesignTokens.track.setFill()
                path.fill()
            }
        }
    }

    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovering = false; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}

extension NSFont {
    /// 圆体变体（SF Pro Rounded）；系统不支持时返回原字体。
    var rounded: NSFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
    }
}
