import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

extension AppDelegate {
    func setupThemeObserver() {
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.themeMode == .auto {
                self.applyCurrentTheme()
            }
        }
    }

    func isEffectiveDark() -> Bool {
        switch themeMode {
        case .dark: return true
        case .light: return false
        case .auto:
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }


    /// 网页主题切换是异步的：稍后读取正文背景色，使顶栏与窗口底色与正文无缝融合。
    func scheduleChromeSync() {
        for delay in [0.05, 0.4, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.syncChromeWithPage() }
        }
    }

    func syncChromeWithPage() {
        syncPageInfo()
        guard let webView = webView else { return }
        webView.evaluateJavaScript(Self.pageBackgroundScript) { [weak self, weak webView] result, _ in
            guard let self, let webView, self.webView === webView,
                  let css = result as? String, let color = Self.parseCSSColor(css) else { return }
            self.panel.backgroundColor = color
            self.topBar?.barColor = color
        }
    }

    static var pageBackgroundScript: String { WebScriptLoader.source("page-background.js") }

    static var pageInfoScript: String { WebScriptLoader.source("page-info.js") }

    /// 顶栏中间显示「书名 · 章节」；非阅读页留空，显示拖拽条。
    func syncPageInfo() {
        guard let webView = webView else {
            topBar?.setTitles(book: "", chapter: "")
            topBar?.progress = nil
            return
        }
        webView.evaluateJavaScript(Self.pageInfoScript) { [weak self, weak webView] result, _ in
            guard let self, let webView, self.webView === webView else { return }
            self.applyPageInfo(result)
        }
    }

    func applyPageInfo(_ result: Any?) {
        // 跳页输入中页面返回 null，保留已确认的进度。
        guard let result, !(result is NSNull) else { return }
        let info = Self.parsePageInfo(result)
        topBar?.setTitles(book: info.book, chapter: info.chapter, pageLabel: info.pageLabel)
        topBar?.progress = info.progress
    }

    static func parsePageInfo(_ result: Any?) -> (book: String, chapter: String, progress: Double?, pageLabel: String) {
        let values = result as? [Any] ?? []
        func string(_ index: Int) -> String {
            guard values.indices.contains(index), let value = values[index] as? String else { return "" }
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let book = string(0), chapter = string(1)
        if values.count >= 5, let current = values[3] as? Int, let total = values[4] as? Int,
           current > 0, current <= total {
            return (book, chapter, Double(current) / Double(total), "\(current) / \(total)")
        }
        if values.count > 2, let progress = (values[2] as? NSNumber)?.doubleValue, (0...1).contains(progress) {
            return (book, chapter, progress, progress.formatted(.percent.precision(.fractionLength(0...2))))
        }
        return (book, chapter, nil, "")
    }

    static func parseCSSColor(_ css: String) -> NSColor? {
        let text = css.trimmingCharacters(in: .whitespaces).lowercased()
        guard text.hasPrefix("rgb") else { return nil }
        let numbers = text.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard numbers.count >= 3 else { return nil }
        let alpha = numbers.count >= 4 ? numbers[3] : 1
        guard alpha > 0.01 else { return nil }
        return NSColor(srgbRed: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: 1)
    }

    static var themeScript: String { WebScriptLoader.source("theme.js") }
    static var themeRestoreScript: String { WebScriptLoader.source("theme-restore.js") }

    /// 让网页跟随所选主题：调用微信读书官方的主题按钮（真实点击）。
    /// 抽屉未显示或正在动画时延后到下次打开（打开动画结束会再次调用 applyCurrentTheme）。
    func applyWebTheme(dark: Bool) {
        guard let webView = webView else { return }
        guard let panel, panel.isVisible, !isAnimating else { return }
        webView.callAsyncJavaScript(Self.themeScript, arguments: ["targetDark": dark], in: nil, in: .page) { [weak self, weak webView] result in
            guard let self, let webView, self.webView === webView,
                  case .success(let value) = result,
                  let info = value as? [String: Any], info["state"] as? String == "click",
                  let x = (info["x"] as? NSNumber)?.doubleValue, let y = (info["y"] as? NSNumber)?.doubleValue else { return }
            // WebKit 只把点击投递给 key window：临时让抽屉成为 key，点击后把焦点还给原窗口（如偏好设置）。
            let previousKey = NSApp.keyWindow
            self.suppressAutoHide = true
            if !self.panel.isKeyWindow { self.panel.makeKey() }
            let clicked = webView.performTrustedClick(atViewportPoint: CGPoint(x: x, y: y))
            if let previousKey, previousKey !== self.panel, previousKey.isVisible { previousKey.makeKey() }
            // resignKey 触发的隐藏检查是异步排队的；排在其后再恢复。
            DispatchQueue.main.async { self.suppressAutoHide = false }
            // 微信读书可能稍后才应用主题类名：复原与重算各做两次（幂等），最后一次校验结果。
            for (delay, isFinal) in [(0.35, false), (1.2, true)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak webView] in
                    guard let self, let webView, self.webView === webView else { return }
                    webView.evaluateJavaScript(Self.themeRestoreScript) { result, _ in
                        if isFinal, !clicked || (result as? Bool).map({ $0 != dark }) == true {
                            NSLog("[WeReadDrawer] 网页主题未能切换到%@", dark ? "暗色" : "亮色")
                        }
                    }
                    self.scheduleChromeSync()
                }
            }
        }
    }

    @objc func toggleThemeMode() {
        let nextMode: ThemeMode = isEffectiveDark() ? .light : .dark
        themeMode = nextMode
        UserDefaults.standard.set(nextMode.rawValue, forKey: "WeReadThemeMode")
        applyCurrentTheme()
        notifyPreferencesChanged()
    }

    @objc func setThemeAuto() {
        themeMode = .auto
        UserDefaults.standard.set(themeMode.rawValue, forKey: "WeReadThemeMode")
        applyCurrentTheme()
        notifyPreferencesChanged()
    }

    @objc func setThemeLight() {
        themeMode = .light
        UserDefaults.standard.set(themeMode.rawValue, forKey: "WeReadThemeMode")
        applyCurrentTheme()
        notifyPreferencesChanged()
    }

    @objc func setThemeDark() {
        themeMode = .dark
        UserDefaults.standard.set(themeMode.rawValue, forKey: "WeReadThemeMode")
        applyCurrentTheme()
        notifyPreferencesChanged()
    }
}
