import Cocoa

class ResizeHandleView: NSView {
    var onResize: ((CGFloat) -> Void)?
    var onResizeEnded: (() -> Void)?
    private var initialMouseX: CGFloat = 0

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        initialMouseX = NSEvent.mouseLocation.x
    }

    override func mouseDragged(with event: NSEvent) {
        let currentMouseX = NSEvent.mouseLocation.x
        let deltaX = initialMouseX - currentMouseX
        initialMouseX = currentMouseX
        onResize?(deltaX)
    }

    override func mouseUp(with event: NSEvent) {
        onResizeEnded?()
    }
}
