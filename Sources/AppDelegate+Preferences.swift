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
        let window = makeUtilityWindow(title: "偏好设置", size: PreferencesView.windowSize)
        window.contentView = Self.fullBleedHost(PreferencesView(model: preferences))
        preferencesWindowController = NSWindowController(window: window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func notifyPreferencesChanged() {
        preferences.refresh()
    }
}
