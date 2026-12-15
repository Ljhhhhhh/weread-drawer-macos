import Cocoa
import SwiftUI

extension AppDelegate {
    /// 统一偏好设置窗口。保持 `.accessory` 激活策略，不会让 Dock 图标闪烁。
    @objc func openPreferences() {
        if let window = preferencesWindowController?.window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        recordSessionTime()
        preferences.hotKeyMessages = [:]
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: PreferencesView.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "偏好设置"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = Self.fullBleedHost(PreferencesView(model: preferences))
        window.center()
        window.delegate = self
        window.level = .floating
        preferencesWindowController = NSWindowController(window: window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func notifyPreferencesChanged() {
        preferences.refresh()
    }
}
