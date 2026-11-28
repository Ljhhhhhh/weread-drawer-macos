import Cocoa

class PageTurnFeedbackView: NSView {
    static let capsuleSize = NSSize(width: 88, height: 28)
    var isHUDEnabled = false
    private var hideWorkItem: DispatchWorkItem?
    private let shadowView = NSView()
    private let capsule = NSView()
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        alphaValue = 0
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        // 方案 C：与目标提示一致的白色浮起胶囊（暗色为卡片灰 + 细描边）。
        capsule.wantsLayer = true
        capsule.layer?.cornerRadius = Self.capsuleSize.height / 2
        capsule.layer?.masksToBounds = true
        capsule.layer?.borderWidth = 0.5
        iconView.imageScaling = .scaleProportionallyDown
        iconView.contentTintColor = DesignTokens.accent
        label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .center
        capsule.addSubview(iconView)
        capsule.addSubview(label)
        shadowView.wantsLayer = true
        shadowView.layer?.shadowColor = NSColor.black.cgColor
        shadowView.layer?.shadowOpacity = 0.16
        shadowView.layer?.shadowRadius = 9
        shadowView.layer?.shadowOffset = CGSize(width: 0, height: -4)
        addSubview(shadowView)
        addSubview(capsule)
        layoutCapsule()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        layoutCapsule()
    }

    private func layoutCapsule() {
        let size = Self.capsuleSize
        capsule.frame = NSRect(x: (bounds.width - size.width) / 2, y: 20, width: size.width, height: size.height)
        shadowView.frame = capsule.frame
        shadowView.layer?.shadowPath = CGPath(roundedRect: shadowView.bounds, cornerWidth: size.height / 2, cornerHeight: size.height / 2, transform: nil)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            capsule.layer?.backgroundColor = DesignTokens.cardFill.cgColor
            capsule.layer?.borderColor = DesignTokens.hairline.cgColor
            capsule.layer?.borderWidth = effectiveAppearance.isDarkMode ? 0.5 : 0
        }
        let iconSize: CGFloat = 12
        let textSize = label.attributedStringValue.size()
        let gap: CGFloat = 5
        let total = iconSize + gap + ceil(textSize.width)
        let startX = (size.width - total) / 2
        iconView.frame = NSRect(x: startX, y: (size.height - iconSize) / 2, width: iconSize, height: iconSize)
        label.frame = NSRect(x: startX + iconSize + gap, y: (size.height - ceil(textSize.height)) / 2, width: ceil(textSize.width) + 2, height: ceil(textSize.height))
    }

    func show(direction: Bool) {
        guard isHUDEnabled else {
            hideWorkItem?.cancel()
            isHidden = true
            return
        }
        let title = direction ? "下一页" : "上一页"
        setAccessibilityLabel(title)
        label.stringValue = title
        iconView.image = NSImage(systemSymbolName: direction ? "chevron.right" : "chevron.left", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        layoutCapsule()
        hideWorkItem?.cancel()
        isHidden = false
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
        let hide = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.animator().alphaValue = 0
            }, completionHandler: {
                if self.alphaValue == 0 { self.isHidden = true }
            })
        }
        hideWorkItem = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: hide)
    }
}
