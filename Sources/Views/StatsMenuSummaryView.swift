import Cocoa
import SwiftUI

/// 概览整块可点，键盘与辅助功能仍由外层 AppKit 按钮处理。
final class StatsMenuSummaryView: NSView {
    static let size = NSSize(width: 340, height: 158)
    var onClick: (() -> Void)?
    private(set) var stats: ReadingStatsSnapshot?
    private var host: NSHostingView<ReadingOverview>?
    private var isHovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        toolTip = "打开阅读统计"
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(stats: ReadingStatsSnapshot) {
        self.stats = stats
        setAccessibilityLabel("今日阅读 \(stats.todayMinutes) / \(stats.goalMinutes) 分钟，连续阅读 \(stats.streakDays) 天，近 7 天阅读 \(formatReadingDuration(minutes: stats.totalMinutes(in: .week)))。打开阅读统计")
        let overview = ReadingOverview(stats: stats, range: .week, compact: true)
        if let host {
            host.rootView = overview
        } else {
            let view = AppDelegate.fullBleedHost(overview)
            view.frame = bounds.insetBy(dx: 12, dy: 10)
            addSubview(view)
            host = view
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { isHovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if isHovering {
            DesignTokens.hoverFill.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 4), xRadius: 12, yRadius: 12).fill()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}
