import Cocoa

class HandlePanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.isReleasedWhenClosed = false
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
    }
}

class HandleView: NSView {
    var onClick: (() -> Void)?
    var onDrop: ((NSPoint) -> Void)?
    var onHoverOpen: (() -> Void)?
    /// 关闭时悬停只做视觉高亮，不会展开抽屉。
    var hoverOpenEnabled = true
    var isLeft = false { didSet { layoutPill(animated: false) } }
    private var didDrag = false
    private(set) var isHovered = false
    private var dragStart = NSPoint.zero
    private var hoverTimer: Timer?
    private var suppressUntil: TimeInterval = 0
    private var hoverAnchor = NSPoint.zero

    func suppressHoverAfterHide() {
        resetHover()
        suppressUntil = ProcessInfo.processInfo.systemUptime + 0.75
    }

    static func allowsHover(now: TimeInterval, suppressedUntil: TimeInterval, buttons: Int, travel: CGFloat) -> Bool {
        now >= suppressedUntil && buttons == 0 && travel < 5
    }
    private let haloLayer = CALayer()
    private let pillLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(haloLayer)
        layer?.addSublayer(pillLayer)
        haloLayer.borderWidth = 0.5
        pillLayer.borderWidth = 0.5
        layoutPill(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self, userInfo: nil))
    }

    override func layout() {
        super.layout()
        layoutPill(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layoutPill(animated: false)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        layoutPill(animated: true)
        hoverTimer?.invalidate()
        hoverTimer = nil
        scheduleHover()
    }

    override func mouseMoved(with event: NSEvent) {
        guard isHovered, hoverTimer != nil else { return }
        let p = NSEvent.mouseLocation
        if hypot(p.x - hoverAnchor.x, p.y - hoverAnchor.y) >= 5 { scheduleHover() }
    }

    private func scheduleHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard hoverOpenEnabled, NSEvent.pressedMouseButtons == 0,
              ProcessInfo.processInfo.systemUptime >= suppressUntil else { return }
        hoverAnchor = NSEvent.mouseLocation
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { [weak self] _ in
            guard let self, self.isHovered, self.hoverOpenEnabled,
                  let window = self.window, window.isVisible else { return }
            self.hoverTimer = nil
            let p = NSEvent.mouseLocation
            guard window.frame.contains(p), Self.allowsHover(now: ProcessInfo.processInfo.systemUptime,
                suppressedUntil: self.suppressUntil, buttons: NSEvent.pressedMouseButtons,
                travel: hypot(p.x - self.hoverAnchor.x, p.y - self.hoverAnchor.y)) else { return }
            self.onHoverOpen?()
        }
    }

    override func mouseExited(with event: NSEvent) {
        resetHover()
    }

    func resetHover() {
        isHovered = false
        layoutPill(animated: true)
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        hoverTimer?.invalidate()
        hoverTimer = nil
        dragStart = NSEvent.mouseLocation
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        guard didDrag || hypot(point.x - dragStart.x, point.y - dragStart.y) > 6 else { return }
        didDrag = true
        resetHover()
        window?.setFrameOrigin(NSPoint(x: point.x - bounds.width / 2, y: point.y - bounds.height / 2))
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag { onDrop?(NSEvent.mouseLocation) } else { onClick?() }
    }

    /// 胶囊通过图层尺寸动画实现 0.15s 呼吸缩放；外层暗色晕边 + 内层亮色微边保证任意背景下可见。
    private func layoutPill(animated: Bool) {
        let height: CGFloat = isHovered ? 96 : 80
        let width: CGFloat = isHovered ? 8 : 4
        let rect = NSRect(x: isLeft ? 2 : bounds.maxX - width - 2, y: (bounds.height - height) / 2, width: width, height: height)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.16)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // 平时中性灰；悬停时染品牌墨青，提示可展开。
            pillLayer.backgroundColor = (isHovered ? DesignTokens.accent : NSColor.systemGray.withAlphaComponent(0.55)).cgColor
            pillLayer.shadowColor = DesignTokens.accent.cgColor
            pillLayer.shadowOpacity = isHovered ? 0.18 : 0
            pillLayer.shadowRadius = 6
            pillLayer.shadowOffset = CGSize(width: 0, height: -2)
            pillLayer.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
            haloLayer.borderColor = NSColor.black.withAlphaComponent(0.28).cgColor
        }
        pillLayer.frame = rect
        pillLayer.cornerRadius = width / 2
        let halo = rect.insetBy(dx: -0.75, dy: -0.75)
        haloLayer.frame = halo
        haloLayer.cornerRadius = halo.width / 2
        CATransaction.commit()
    }
}
