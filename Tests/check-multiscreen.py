#!/usr/bin/env python3
"""Compile actual app code and exercise handles on the attached displays."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_harness  # noqa: E402

check = r'''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
class TestDelegate: AppDelegate {
    override func applyCurrentTheme() {}
}
let delegate = TestDelegate()
delegate.setupStatusItem()
delegate.setupPanel()
delegate.setupHandle()
delegate.setupScreenObserver()
let drawer = delegate.panel!
func settle() {
    let deadline = Date().addingTimeInterval(2)
    repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    while delegate.isAnimating && Date() < deadline
    assert(!delegate.isAnimating)
}
assert(delegate.handles.count == NSScreen.screens.count)
assert(delegate.handles.allSatisfy { $0.panel.isVisible })
for index in delegate.handles.indices {
    let handle = delegate.handles[index]
    assert(handle.panel.frame.maxX == handle.screen.visibleFrame.maxX)
    // 把手默认沿边缘居中（WeReadHandleVerticalMode = center），只要求完整位于可见区域内。
    assert(handle.screen.visibleFrame.contains(handle.panel.frame))
    let view = handle.panel.contentView as! HandleView
    for trigger in [view.onClick, view.onHoverOpen] {
        trigger!()
        settle()
        assert(delegate.panel === drawer)
        assert(delegate.drawerScreen == handle.screen)
        assert(abs(drawer.frame.maxX - handle.screen.visibleFrame.maxX) < 1)
        assert(!handle.panel.isVisible)
        assert(delegate.handles.filter { $0.screen != handle.screen }.allSatisfy { $0.panel.isVisible })
        delegate.hideDrawer()
        settle()
        assert(delegate.handles.allSatisfy { $0.panel.isVisible })
    }
    view.onClick!()
    settle()
}
NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
assert(delegate.handles.count == NSScreen.screens.count)
delegate.hideDrawer()
settle()
assert(delegate.handles.allSatisfy { $0.panel.isVisible })
print("PASS: click, hover, shared drawer, hide and screen refresh on \(NSScreen.screens.count) displays")
'''
test_harness.compile_and_run_swift_script('MultiScreenCheck', check)
