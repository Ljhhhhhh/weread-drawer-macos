import Cocoa

/// 抽屉底部的一次性胶囊提示：「今日目标达成 · 连续 N 天」，停留 2 秒后淡出。
final class GoalToastView: NSView {
    static let height: CGFloat = 36
    private let capsule = NSView()
    private let badge = NSView()
    private let check = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var hideWorkItem: DispatchWorkItem?
    private(set) var lastMessage: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        alphaValue = 0
        wantsLayer = true
        capsule.wantsLayer = true
        capsule.layer?.cornerRadius = Self.height / 2
        capsule.layer?.shadowColor = NSColor.black.cgColor
        capsule.layer?.shadowOpacity = 0.16
        capsule.layer?.shadowRadius = 14
        capsule.layer?.shadowOffset = CGSize(width: 0, height: -8)
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 11
        check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        check.contentTintColor = .white
        label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .labelColor
        badge.addSubview(check)
        capsule.addSubview(badge)
        capsule.addSubview(label)
        addSubview(capsule)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        layoutCapsule()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            capsule.layer?.backgroundColor = DesignTokens.cardFill.cgColor
            capsule.layer?.borderColor = DesignTokens.hairline.cgColor
            capsule.layer?.borderWidth = effectiveAppearance.isDarkMode ? 0.5 : 0
            badge.layer?.backgroundColor = DesignTokens.warm.cgColor
        }
    }

    private func layoutCapsule() {
        let textWidth = ceil(label.attributedStringValue.size().width) + 2
        let width = 8 + 22 + 8 + textWidth + 16
        capsule.frame = NSRect(x: (bounds.width - width) / 2, y: 64, width: width, height: Self.height)
        capsule.layer?.shadowPath = CGPath(roundedRect: capsule.bounds, cornerWidth: Self.height / 2, cornerHeight: Self.height / 2, transform: nil)
        badge.frame = NSRect(x: 8, y: 7, width: 22, height: 22)
        check.frame = badge.bounds.insetBy(dx: 5, dy: 5)
        let textHeight = ceil(label.attributedStringValue.size().height)
        label.frame = NSRect(x: 38, y: (Self.height - textHeight) / 2, width: textWidth, height: textHeight)
    }

    func show(message: String) {
        lastMessage = message
        label.stringValue = message
        setAccessibilityLabel(message)
        updateColors()
        layoutCapsule()
        hideWorkItem?.cancel()
        isHidden = false
        capsule.layer?.setAffineTransform(CGAffineTransform(scaleX: 0.92, y: 0.92))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.4, 0.64, 1)
            animator().alphaValue = 1
            capsule.layer?.setAffineTransform(.identity)
        }
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        let hide = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                self.animator().alphaValue = 0
            }, completionHandler: {
                if self.alphaValue == 0 { self.isHidden = true }
            })
        }
        hideWorkItem = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: hide)
    }
}
