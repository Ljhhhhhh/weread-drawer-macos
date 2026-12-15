import Cocoa
import Carbon

final class StatusMenuPopover: NSPopover, NSPopoverDelegate {
    private let onClose: () -> Void

    init(menu: NSMenu, summary: StatsMenuSummaryView, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init()
        let content = StatusMenuContentView(menu: menu, summary: summary)
        content.popover = self
        let controller = NSViewController()
        controller.view = content
        contentViewController = controller
        contentSize = content.frame.size
        appearance = NSApp.appearance
        behavior = .transient
        animates = false
        delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func popoverDidShow(_ notification: Notification) {
        contentViewController?.view.window?.makeFirstResponder(contentViewController?.view)
    }

    func popoverDidClose(_ notification: Notification) {
        onClose()
    }
}

private final class StatusMenuContentView: NSView {
    weak var popover: NSPopover?
    private var rows: [StatusMenuRow] = []
    private weak var selectedRow: StatusMenuRow?
    private var hoverTimer: Timer?
    private weak var openSubmenu: NSMenu?

    override var acceptsFirstResponder: Bool { true }

    init(menu: NSMenu, summary: StatsMenuSummaryView) {
        let entries = menu.items.filter { !$0.isHidden }
        let width = summary.frame.width
        let rowHeight: CGFloat = 29
        let height = summary.frame.height + 13 + entries.reduce(CGFloat.zero) { $0 + ($1.isSeparatorItem ? 10 : rowHeight) }
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let surface = AppDelegate.fullBleedHost(PanelSurface(tone: .reading))
        surface.frame = bounds
        addSubview(surface)
        var y = height - summary.frame.height
        addSubview(summary)
        summary.setFrameOrigin(NSPoint(x: 0, y: y))
        y -= 4
        for item in entries {
            if item.isSeparatorItem {
                let line = NSBox(frame: NSRect(x: 17, y: y - 5, width: width - 34, height: 1))
                line.boxType = .separator
                addSubview(line)
                y -= 10
            } else {
                y -= rowHeight
                let row = StatusMenuRow(item: item, frame: NSRect(x: 8, y: y, width: width - 16, height: rowHeight))
                row.target = self
                row.action = #selector(activate(_:))
                row.onHover = { [weak self, weak row] entered in
                    guard let self, let row else { return }
                    if entered {
                        self.hover(row)
                    } else if self.selectedRow === row && self.openSubmenu == nil {
                        self.select(nil)
                    }
                }
                rows.append(row)
                addSubview(row)
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func select(_ row: StatusMenuRow?) {
        hoverTimer?.invalidate()
        selectedRow?.isHighlighted = false
        selectedRow = row
        row?.isHighlighted = true
    }

    private func hover(_ row: StatusMenuRow) {
        select(row)
        guard row.item.submenu != nil, openSubmenu == nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self, weak row] _ in
            guard let self, let row, self.selectedRow === row, self.popover?.isShown == true else { return }
            self.activate(row)
        }
    }

    @objc private func activate(_ row: StatusMenuRow) {
        guard row.isEnabled else { return }
        select(row)
        if let submenu = row.item.submenu {
            guard openSubmenu == nil, let window, let screen = window.screen else { return }
            let rightEdge = window.convertPoint(toScreen: row.convert(NSPoint(x: row.bounds.maxX, y: 0), to: nil)).x
            let x = rightEdge + submenu.size.width <= screen.visibleFrame.maxX ? row.bounds.maxX + 3 : -submenu.size.width - 3
            openSubmenu = submenu
            // 原生子菜单跟踪期间不会向主面板发送鼠标进入事件。
            let tracking = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak row, weak submenu] _ in
                guard let self, let row, let submenu, let window = self.window else { return }
                let pointer = self.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
                if self.bounds.contains(pointer) && !row.frame.contains(pointer) {
                    submenu.cancelTracking()
                }
            }
            RunLoop.main.add(tracking, forMode: .eventTracking)
            let top = row.isFlipped ? row.bounds.minY : row.bounds.maxY
            let performed = submenu.popUp(positioning: nil, at: NSPoint(x: x, y: top), in: row)
            tracking.invalidate()
            openSubmenu = nil
            if performed {
                popover?.close()
            } else {
                let pointer = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
                if let next = rows.first(where: { $0 !== row && $0.isEnabled && $0.frame.contains(pointer) }) {
                    hover(next)
                }
            }
        } else if let action = row.item.action {
            popover?.close()
            NSApp.sendAction(action, to: row.item.target, from: row.item)
        }
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Escape:
            popover?.close()
        case kVK_DownArrow, kVK_UpArrow:
            let enabled = rows.filter(\.isEnabled)
            guard !enabled.isEmpty else { return }
            let down = Int(event.keyCode) == kVK_DownArrow
            if let current = enabled.firstIndex(where: { $0 === selectedRow }) {
                let offset = down ? 1 : -1
                select(enabled[(current + offset + enabled.count) % enabled.count])
            } else {
                select(down ? enabled.first : enabled.last)
            }
        case kVK_RightArrow, kVK_Return, kVK_Space, kVK_ANSI_KeypadEnter:
            if let selectedRow, Int(event.keyCode) != kVK_RightArrow || selectedRow.item.submenu != nil {
                activate(selectedRow)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let row = rows.first(where: {
            $0.isEnabled && !$0.item.keyEquivalent.isEmpty &&
            $0.item.keyEquivalent.caseInsensitiveCompare(event.charactersIgnoringModifiers ?? "") == .orderedSame &&
            $0.item.keyEquivalentModifierMask == event.modifierFlags.intersection([.command, .option, .shift, .control])
        }) {
            activate(row)
            return true
        }
        for row in rows where row.isEnabled {
            if row.item.submenu?.performKeyEquivalent(with: event) == true {
                popover?.close()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class StatusMenuRow: NSButton {
    let item: NSMenuItem
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?
    private let detail: String
    private let icon = NSImageView()

    private var symbol: String {
        switch item.action {
        case #selector(AppDelegate.toggleDrawer): return item.title == "收起抽屉" ? "rectangle.compress.vertical" : "book"
        case #selector(AppDelegate.togglePin): return item.state == .on ? "pin.fill" : "pin"
        case #selector(AppDelegate.goShelf): return "books.vertical"
        case #selector(AppDelegate.openStatsDashboard): return "chart.bar"
        case #selector(AppDelegate.openPreferences): return "gearshape"
        case #selector(AppDelegate.quitApp): return "power"
        default:
            switch item.title {
            case "阅读外观": return "textformat.size"
            case "窗口布局": return "rectangle.split.2x1"
            case "最近阅读": return "clock.arrow.circlepath"
            default: return "arrow.triangle.2.circlepath"
            }
        }
    }

    init(item: NSMenuItem, frame: NSRect) {
        self.item = item
        detail = item.representedObject as? String ?? (item.keyEquivalent.isEmpty ? "" : "⌘" + item.keyEquivalent.uppercased())
        super.init(frame: frame)
        title = item.title
        isBordered = false
        isEnabled = item.isEnabled || item.submenu != nil
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.frame = NSRect(x: 9, y: (frame.height - 18) / 2, width: 18, height: 18)
        icon.contentTintColor = !isEnabled ? .disabledControlTextColor : item.state == .on || item.action == #selector(AppDelegate.toggleDrawer) ? DesignTokens.accent : DesignTokens.secondaryText
        icon.setAccessibilityElement(false)
        addSubview(icon)
        if !detail.isEmpty { setAccessibilityValue(detail) }
        if item.state == .on { setAccessibilityValue("已开启") }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        hoverArea = area
        super.updateTrackingAreas()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

    override func mouseEntered(with event: NSEvent) { if isEnabled { onHover?(true) } }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            DesignTokens.hoverFill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        let foreground: NSColor = isEnabled ? .labelColor : .disabledControlTextColor
        let secondary: NSColor = isEnabled ? DesignTokens.secondaryText : .disabledControlTextColor
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let right = bounds.maxX - 12
        let hasSubmenu = item.submenu != nil
        let detailAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: secondary]
        let detailSize = (detail as NSString).size(withAttributes: detailAttributes)
        let detailRight = hasSubmenu ? right - 14 : right
        (detail as NSString).draw(at: NSPoint(x: detailRight - detailSize.width, y: (bounds.height - detailSize.height) / 2), withAttributes: detailAttributes)
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: foreground]
        let y = (bounds.height - (title as NSString).size(withAttributes: titleAttributes).height) / 2
        (title as NSString).draw(at: NSPoint(x: 36, y: y), withAttributes: titleAttributes)
        if item.state == .on {
            ("✓" as NSString).draw(at: NSPoint(x: right - 12, y: y), withAttributes: [.font: font, .foregroundColor: DesignTokens.accent])
        }
        if hasSubmenu {
            let chevron = NSBezierPath()
            chevron.move(to: NSPoint(x: right - 5, y: bounds.midY + 4))
            chevron.line(to: NSPoint(x: right - 1, y: bounds.midY))
            chevron.line(to: NSPoint(x: right - 5, y: bounds.midY - 4))
            chevron.lineWidth = 1.25
            chevron.lineCapStyle = .round
            chevron.lineJoinStyle = .round
            secondary.setStroke()
            chevron.stroke()
        }
    }
}
