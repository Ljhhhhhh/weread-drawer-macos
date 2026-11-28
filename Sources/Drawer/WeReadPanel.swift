import Cocoa

class WeReadPanel: NSPanel {
    var onEscapePressed: (() -> Void)?
    var onResignKey: (() -> Void)?
    var onUserActivity: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel: onUserActivity?()
        default: break
        }
        super.sendEvent(event)
    }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isMovableByWindowBackground = false
        self.backgroundColor = NSColor.windowBackgroundColor
        self.hasShadow = true
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true
    }
    override var canBecomeKey: Bool { return true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
