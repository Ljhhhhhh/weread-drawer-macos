import Cocoa

/// 状态栏菜单顶部的白色浮起卡片：今日目标环 + 今日/目标分钟 + 连续天数 + 一周打卡圆点。点击打开统计。
final class StatsMenuSummaryView: NSView {
    static let size = NSSize(width: 292, height: 80)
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

    /// 兼容旧调用：只有今日文本与连续天数时的简化更新。
    func update(todayText: String, streakDays: Int) {
        setAccessibilityLabel("今日阅读 \(todayText)，连续阅读 \(streakDays) 天。打开阅读统计")
        needsDisplay = true
    }

    func update(stats: ReadingStatsSnapshot) {
        self.stats = stats
        setAccessibilityLabel("今日阅读 \(stats.todayMinutes) / \(stats.goalMinutes) 分钟，连续阅读 \(stats.streakDays) 天。打开阅读统计")
        needsDisplay = true
    }

    private var cardRect: NSRect { bounds.insetBy(dx: 6, dy: 5) }

    override func draw(_ dirtyRect: NSRect) {
        let card = cardRect
        let dark = effectiveAppearance.isDarkMode
        if !dark {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
            shadow.shadowBlurRadius = 8
            shadow.shadowOffset = NSSize(width: 0, height: -2)
            shadow.set()
            DesignTokens.cardFill.setFill()
            NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        (isHovering ? DesignTokens.accentWash : DesignTokens.cardFill).setFill()
        NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10).fill()
        if dark {
            DesignTokens.hairline.setStroke()
            let border = NSBezierPath(roundedRect: card.insetBy(dx: 0.25, dy: 0.25), xRadius: 10, yRadius: 10)
            border.lineWidth = 0.5
            border.stroke()
        }

        let stats = self.stats
        let progress = min(max(stats?.todayProgress ?? 0, 0), 1)
        // 目标环
        let ringRect = NSRect(x: card.minX + 12, y: card.midY - 24, width: 48, height: 48)
        let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
        let radius = ringRect.width / 2 - 3
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = 6
        DesignTokens.track.setStroke()
        track.stroke()
        if progress > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * progress, clockwise: true)
            arc.lineWidth = 6
            arc.lineCapStyle = .round
            DesignTokens.accent.setStroke()
            arc.stroke()
        }
        let minutesText = "\(stats?.todayMinutes ?? 0)" as NSString
        let ringFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold).rounded
        let ringAttrs: [NSAttributedString.Key: Any] = [.font: ringFont, .foregroundColor: NSColor.labelColor]
        let ringSize = minutesText.size(withAttributes: ringAttrs)
        minutesText.draw(at: NSPoint(x: center.x - ringSize.width / 2, y: center.y - ringSize.height / 2), withAttributes: ringAttrs)

        // 文本
        let textX = ringRect.maxX + 14
        let title = "今日 \(stats?.todayMinutes ?? 0) / \(stats?.goalMinutes ?? 30) 分钟" as NSString
        title.draw(at: NSPoint(x: textX, y: card.midY + 6), withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        let streak = "连续 \(stats?.streakDays ?? 0) 天" as NSString
        let streakAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: DesignTokens.warm]
        let streakSize = streak.size(withAttributes: streakAttrs)
        streak.draw(at: NSPoint(x: card.maxX - 12 - streakSize.width, y: card.midY + 8), withAttributes: streakAttrs)

        // 一周打卡圆点
        let days = Array((stats?.recentDays ?? []).suffix(7))
        let dot: CGFloat = 14
        for (index, day) in days.enumerated() {
            let rect = NSRect(x: textX + CGFloat(index) * (dot + 6), y: card.midY - 20, width: dot, height: dot)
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
        enclosingMenuItem?.menu?.cancelTracking()
        DispatchQueue.main.async { [weak self] in self?.onClick?() }
    }

    override func accessibilityPerformPress() -> Bool {
        enclosingMenuItem?.menu?.cancelTracking()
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
