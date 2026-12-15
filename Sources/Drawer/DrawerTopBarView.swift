import Cocoa

/// 拖拽区：两行显示「书名 / 章节」，按住即可拖动抽屉，松手吸附到最近一角。
class DrawerDragView: NSView {
    var onDrop: ((NSPoint) -> Void)?
    private(set) var bookTitle = ""
    private(set) var chapterTitle = ""
    private(set) var pageLabel = ""
    /// 兼容单行标题：「书名 · 章节」。
    var title: String {
        get { [bookTitle, chapterTitle].filter { !$0.isEmpty }.joined(separator: " · ") }
        set {
            let parts = newValue.components(separatedBy: " · ")
            setTitles(book: parts.first ?? "", chapter: parts.dropFirst().joined(separator: " · "))
        }
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
        onDrop?(NSEvent.mouseLocation)
    }

    func setTitles(book: String, chapter: String, pageLabel: String = "") {
        guard book != bookTitle || chapter != chapterTitle || pageLabel != self.pageLabel else { return }
        bookTitle = book
        chapterTitle = chapter
        self.pageLabel = pageLabel
        needsDisplay = true
        setAccessibilityLabel(title.isEmpty ? "拖动抽屉" : [title, pageLabel].filter { !$0.isEmpty }.joined(separator: "，"))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !bookTitle.isEmpty else {
            DesignTokens.track.setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - 16, y: bounds.midY - 2, width: 32, height: 4), xRadius: 2, yRadius: 2).fill()
            return
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let bookAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        let chapterAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: DesignTokens.secondaryText, .paragraphStyle: style]
        let bookHeight = ceil(("书" as NSString).size(withAttributes: bookAttrs).height)
        let chapterHeight = ceil(("书" as NSString).size(withAttributes: chapterAttrs).height)
        let width = bounds.width - 8
        if chapterTitle.isEmpty && pageLabel.isEmpty {
            (bookTitle as NSString).draw(in: NSRect(x: 4, y: (bounds.height - bookHeight) / 2, width: width, height: bookHeight), withAttributes: bookAttrs)
        } else {
            let total = bookHeight + chapterHeight
            let bottom = (bounds.height - total) / 2 + 1
            // 先留出页码宽度，窄窗口下只截断章节名。
            let suffix = chapterTitle.isEmpty || pageLabel.isEmpty ? pageLabel : "  ·  " + pageLabel
            let pageWidth = ceil((suffix as NSString).size(withAttributes: chapterAttrs).width)
            let chapterWidth = max(0, min(width - pageWidth, ceil((chapterTitle as NSString).size(withAttributes: chapterAttrs).width)))
            let left = bounds.midX - (chapterWidth + pageWidth) / 2
            (chapterTitle as NSString).draw(in: NSRect(x: left, y: bottom, width: chapterWidth, height: chapterHeight), withAttributes: chapterAttrs)
            (suffix as NSString).draw(in: NSRect(x: left + chapterWidth, y: bottom, width: pageWidth, height: chapterHeight), withAttributes: chapterAttrs)
            (bookTitle as NSString).draw(in: NSRect(x: 4, y: bottom + chapterHeight, width: width, height: bookHeight), withAttributes: bookAttrs)
        }
    }
}

/// 顶栏图标按钮：28×28，悬停出现浅底色，激活态（已固定、目录已开）使用品牌色。
final class TopBarButton: NSButton {
    var menuProvider: (() -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() ?? super.menu(for: event) }
    var isActive = false { didSet { updateStyle() } }
    private var isHovering = false
    private var hoverArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

    convenience init(symbol: String, toolTip: String, identifier: String, target: AnyObject?, action: Selector) {
        self.init(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        self.target = target
        self.action = action
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = DesignTokens.controlRadius
        self.toolTip = toolTip
        setAccessibilityIdentifier(identifier)
        setAccessibilityLabel(toolTip)
        setSymbol(symbol, description: toolTip)
        updateStyle()
    }

    func setSymbol(_ name: String, description: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular))
    }

    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        updateStyle()
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        updateStyle()
        super.mouseExited(with: event)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyle()
    }

    /// 状态切换时的轻微回弹：1.0 → 1.08 → 1.0。
    func bounce() {
        guard let layer else { return }
        let w = bounds.width / 2, h = bounds.height / 2
        func scaled(_ s: CGFloat) -> NSValue {
            var t = CATransform3DMakeTranslation(w, h, 0)
            t = CATransform3DScale(t, s, s, 1)
            t = CATransform3DTranslate(t, -w, -h, 0)
            return NSValue(caTransform3D: t)
        }
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = [scaled(1), scaled(1.08), scaled(0.98), scaled(1)]
        animation.keyTimes = [0, 0.4, 0.75, 1]
        animation.duration = 0.35
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: "bounce")
    }

    private func updateStyle() {
        contentTintColor = isActive ? DesignTokens.accent : (isHovering ? .labelColor : DesignTokens.secondaryText)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill: NSColor = isActive ? DesignTokens.accentWash : (isHovering ? DesignTokens.hoverFill : .clear)
            layer?.backgroundColor = fill.cgColor
        }
    }
}

/// 抽屉顶栏：左侧书架/目录，中间书名与拖拽吸附，右侧固定/明暗切换。
final class DrawerTopBarView: NSView {
    static let height: CGFloat = 36
    let dragView: DrawerDragView
    let shelfButton: TopBarButton
    let catalogButton: TopBarButton
    let pinButton: TopBarButton
    let themeButton: TopBarButton
    var barColor: NSColor = DesignTokens.paper { didSet { needsDisplay = true } }
    /// 全书阅读进度（0…1），nil 时不显示进度线。
    var progress: Double? { didSet { needsDisplay = true } }
    private(set) var chapterDetail = ""
    func setChapterDetail(_ value: String) {
        guard chapterDetail != value else { return }
        chapterDetail = value
        dragView.toolTip = value.isEmpty ? "拖动定位窗口，推向屏幕边缘收起" : value + (value.contains("分钟") ? " · 按每分钟约 400 字估算" : "")
        toolTip = value.isEmpty ? nil : dragView.toolTip
    }
    private(set) var isPinned = false
    private var isHovered = false
    private var hoverArea: NSTrackingArea?

    init(frame frameRect: NSRect, target: AnyObject) {
        dragView = DrawerDragView(frame: .zero)
        shelfButton = TopBarButton(symbol: "books.vertical", toolTip: "回到书架", identifier: "drawer.topbar.shelf", target: target, action: #selector(AppDelegate.goShelf))
        catalogButton = TopBarButton(symbol: "list.bullet", toolTip: "当前书籍目录", identifier: "drawer.topbar.catalog", target: target, action: #selector(AppDelegate.toggleCatalog))
        pinButton = TopBarButton(symbol: "pin", toolTip: "固定窗口", identifier: "drawer.topbar.pin", target: target, action: #selector(AppDelegate.togglePin))
        themeButton = TopBarButton(symbol: "sun.max", toolTip: "切换亮/暗色主题 (⌥T)", identifier: "drawer.topbar.theme", target: target, action: #selector(AppDelegate.toggleThemeMode))
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityIdentifier("drawer.topbar")
        let h = frameRect.height
        let y = (h - 30) / 2 + 1
        shelfButton.frame.origin = NSPoint(x: 8, y: y)
        catalogButton.frame.origin = NSPoint(x: 40, y: y)
        themeButton.frame.origin = NSPoint(x: frameRect.width - 38, y: y)
        pinButton.frame.origin = NSPoint(x: frameRect.width - 70, y: y)
        themeButton.autoresizingMask = [.minXMargin]
        pinButton.autoresizingMask = [.minXMargin]
        dragView.frame = NSRect(x: 74, y: 2, width: max(0, frameRect.width - 148), height: h - 2)
        dragView.autoresizingMask = [.width]
        dragView.toolTip = "拖动定位窗口，推向屏幕边缘收起"
        addSubview(dragView)
        for button in [shelfButton, catalogButton, pinButton, themeButton] { addSubview(button) }
        catalogButton.setAccessibilityLabel("打开或关闭当前书籍目录")
        catalogButton.isHidden = true
        catalogButton.isEnabled = false
        refreshAlpha(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        barColor.setFill()
        bounds.fill()
        // 底边：全书进度细条（圆头 2pt，左右留 16pt）；无进度时退化为发丝分隔线。
        if let progress {
            let track = NSRect(x: 16, y: 0, width: bounds.width - 32, height: 2)
            DesignTokens.track.setFill()
            NSBezierPath(roundedRect: track, xRadius: 1, yRadius: 1).fill()
            var filled = track
            filled.size.width = track.width * CGFloat(min(max(progress, 0), 1))
            DesignTokens.accent.setFill()
            NSBezierPath(roundedRect: filled, xRadius: 1, yRadius: 1).fill()
        } else {
            DesignTokens.hairline.setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: 0.5).fill()
        }
    }

    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshAlpha(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshAlpha(animated: true)
    }

    func setTitle(_ title: String) {
        dragView.title = title
    }

    func setTitles(book: String, chapter: String, pageLabel: String = "") {
        dragView.setTitles(book: book, chapter: chapter, pageLabel: pageLabel)
    }

    func setPinned(_ pinned: Bool) {
        let changed = pinned != isPinned
        isPinned = pinned
        if changed { pinButton.bounce() }
        pinButton.setSymbol(pinned ? "pin.fill" : "pin", description: pinned ? "取消固定窗口" : "固定窗口")
        pinButton.toolTip = pinned ? "取消固定窗口" : "固定窗口"
        pinButton.isActive = pinned
        pinButton.setAccessibilityValue(pinned ? "已固定" : "未固定")
        refreshAlpha(animated: false)
    }

    func setCatalogOpen(_ open: Bool) {
        catalogButton.isActive = open
        catalogButton.setAccessibilityValue(open ? "已打开" : "已关闭")
        refreshAlpha(animated: false)
    }

    func setDark(_ dark: Bool) {
        themeButton.setSymbol(dark ? "moon" : "sun.max", description: dark ? "当前为暗色主题" : "当前为亮色主题")
    }

    /// 平时 62%，鼠标进入顶栏 0.15s 提亮到 100%；激活态按钮保持高亮。
    func refreshAlpha(animated: Bool) {
        let apply = {
            for button in [self.shelfButton, self.catalogButton, self.pinButton, self.themeButton] {
                let alpha: CGFloat = self.isHovered ? 1.0 : (button.isActive ? 1.0 : 0.62)
                (animated ? button.animator() : button).alphaValue = alpha
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                apply()
            }
        } else {
            apply()
        }
    }
}

/// 抽屉朝向屏幕内容一侧的 0.5pt 描边，避免暗色抽屉与深色桌面融为一体。
final class DrawerEdgeLineView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    var lineColor: NSColor = DesignTokens.edgeStroke { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        lineColor.setFill()
        bounds.fill()
    }
}
