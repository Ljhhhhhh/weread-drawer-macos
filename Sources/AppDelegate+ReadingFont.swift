import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

extension AppDelegate {
    /// 正文字体在偏好设置「外观」中直接选择，不再另开窗口。
    @objc func openReadingFontPicker() {
        loadReadingFontFamilies()
        preferences.pane = .appearance
        openPreferences()
    }

    /// 首次进入「外观」或系统字体变化时加载已安装字体列表。
    func loadReadingFontFamilies(force: Bool = false) {
        guard force || readingFont.families.isEmpty else { return }
        readingFont.families = ReadingFontFamily.available()
        if !readingFont.family.isEmpty && !readingFont.families.contains(where: { $0.id == readingFont.family }) {
            readingFont.message = "所选字体已停用或移除，当前使用微信读书默认字体。"
        }
    }

    func setReadingFont(_ family: String) {
        readingFont.family = family
        UserDefaults.standard.set(family, forKey: ReadingFontPreference.key)
        applyReadingFont()
        if !family.isEmpty && !readingFont.isApplying && readingFont.message == nil {
            readingFont.message = "已保存。打开书籍后应用。"
        }
    }

    @objc func readingFontsChanged(_ notification: Notification) {
        if !readingFont.families.isEmpty {
            loadReadingFontFamilies(force: true)
        }
        applyReadingFont()
    }

    func applyReadingFont() {
        readingFontRequest += 1
        let request = readingFontRequest
        let family = readingFont.family
        let manager = NSFontManager.shared
        let font = !family.isEmpty && manager.availableFontFamilies.contains(family)
            ? ReadingFontFamily.regularFont(for: family) : nil
        let missing = !family.isEmpty && font == nil
        readingFont.message = missing ? "所选字体已停用或移除，当前使用微信读书默认字体。" : nil
        guard let webView, let url = webView.url,
              url.scheme == "https", url.host == "weread.qq.com", url.path.hasPrefix("/web/reader/") else {
            readingFont.isApplying = false
            return
        }
        guard !family.isEmpty || webView.hasReadingFontOverride else {
            readingFont.isApplying = false
            return
        }
        if font != nil { webView.hasReadingFontOverride = true }
        readingFont.isApplying = true
        webView.callAsyncJavaScript(
            Self.readingFontScript,
            arguments: ["fontName": font?.fontName ?? "", "request": request],
            in: nil,
            in: .page
        ) { [weak self, weak webView] result in
            guard let self, let webView, self.webView === webView, self.readingFontRequest == request else { return }
            self.readingFont.isApplying = false
            switch result {
            case .success(let value) where value as? String == "applied":
                if font == nil { webView.hasReadingFontOverride = false }
                if !missing {
                    self.readingFont.message = family.isEmpty ? nil : "已应用到正文。"
                }
            case .success(let value) where value as? String == "unsupported":
                self.readingFont.message = "当前页面无法更换正文字体。"
            case .success(let value) where value as? String == "fallback":
                webView.hasReadingFontOverride = false
                self.readingFont.message = "无法使用所选字体，已恢复微信读书默认字体。"
            default:
                self.readingFont.message = "字体未能应用，请刷新阅读页后重试。"
            }
        }
    }

    static var readingFontScript: String { WebScriptLoader.source("reading-font.js") }
}
