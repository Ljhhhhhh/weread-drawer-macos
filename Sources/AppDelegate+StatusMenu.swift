import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

extension AppDelegate {
    /// 辅助应用不显示菜单栏，但主菜单的快捷键仍然生效：次级窗口需要 ⌘W 和文本编辑快捷键。
    func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    static let widthPresets: [(width: Int, title: String)] = [(420, "精简"), (520, "标准"), (680, "宽屏"), (840, "沉浸")]
    static let heightPresets: [(percent: Int, title: String)] = [(100, "全屏高度"), (85, "85% 高度"), (70, "70% 高度"), (55, "55% 高度")]
    static let cornerTitles = ["左上角", "右上角", "左下角", "右下角"]

    /// 状态栏菜单只保留高频操作与「边看边调」的布局预设；其余配置统一放进「偏好设置…」。
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let url = Bundle.main.url(forResource: "MenuBar-template", withExtension: "pdf"),
               let image = NSImage(contentsOf: url) {
                image.size = NSSize(width: 18, height: 18)
                image.isTemplate = true
                image.accessibilityDescription = "WeRead Drawer"
                button.image = image
            } else {
                button.title = "W"
            }
        }
        let menu = NSMenu()
        // 顶部统计摘要卡（取代带 Emoji 的长标题与统计子菜单），点击打开看板。
        let summary = StatsMenuSummaryView(frame: .zero)
        summary.onClick = { [weak self] in self?.openStatsDashboard() }
        let statsRootItem = NSMenuItem(title: "今日 0 分钟 · 累计 0 分钟", action: nil, keyEquivalent: "")
        let chart = NSImage(systemSymbolName: "chart.bar", accessibilityDescription: "阅读统计")
        chart?.isTemplate = true
        statsRootItem.image = chart
        statsRootItem.view = summary
        menu.addItem(statsRootItem)
        statsMenuItem = statsRootItem
        statsSummaryView = summary

        menu.addItem(NSMenuItem(title: "显示/隐藏抽屉", action: #selector(toggleDrawer), keyEquivalent: ""))
        let pinItem = NSMenuItem(title: "固定窗口", action: #selector(togglePin), keyEquivalent: "")
        pinItem.state = isPinned ? .on : .off
        menu.addItem(pinItem)

        menu.addItem(NSMenuItem.separator())
        let widthMenu = NSMenu()
        for preset in Self.widthPresets {
            let item = NSMenuItem(title: "\(preset.title) (\(preset.width)px)", action: #selector(setWidthPreset(_:)), keyEquivalent: "")
            item.tag = preset.width
            widthMenu.addItem(item)
        }
        let widthItem = NSMenuItem(title: "抽屉宽度", action: nil, keyEquivalent: "")
        widthItem.submenu = widthMenu
        menu.addItem(widthItem)

        let heightMenu = NSMenu()
        for preset in Self.heightPresets {
            let item = NSMenuItem(title: preset.percent == 100 ? "全屏高度 (100%)" : preset.title, action: #selector(setMaxHeightPreset(_:)), keyEquivalent: "")
            item.tag = preset.percent
            heightMenu.addItem(item)
        }
        let heightItem = NSMenuItem(title: "抽屉高度", action: nil, keyEquivalent: "")
        heightItem.submenu = heightMenu
        menu.addItem(heightItem)

        let cornerItem = NSMenuItem(title: "抽屉位置", action: nil, keyEquivalent: "")
        let cornerMenu = NSMenu()
        for (tag, title) in Self.cornerTitles.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(setCorner(_:)), keyEquivalent: "")
            item.tag = tag
            item.target = self
            cornerMenu.addItem(item)
        }
        cornerItem.submenu = cornerMenu
        menu.addItem(cornerItem)

        let themeItem = NSMenuItem(title: "外观主题", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        themeMenu.addItem(NSMenuItem(title: "跟随系统", action: #selector(setThemeAuto), keyEquivalent: ""))
        themeMenu.addItem(NSMenuItem(title: "亮色模式", action: #selector(setThemeLight), keyEquivalent: ""))
        themeMenu.addItem(NSMenuItem(title: "暗色模式", action: #selector(setThemeDark), keyEquivalent: ""))
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "回到书架", action: #selector(goShelf), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "刷新页面", action: #selector(reloadPage), keyEquivalent: "r"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "阅读统计…", action: #selector(openStatsDashboard), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "偏好设置…", action: #selector(openPreferences), keyEquivalent: ","))
        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        updateItem.target = updaterController
        menu.addItem(updateItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q"))
        // 方案 C：常用项配 15pt 线性图标（模板图，随菜单高亮自动反色）。
        let symbols: [Selector: String] = [
            #selector(toggleDrawer): "sidebar.right",
            #selector(togglePin): "pin",
            #selector(goShelf): "books.vertical",
            #selector(reloadPage): "arrow.clockwise",
            #selector(openStatsDashboard): "chart.bar",
            #selector(openPreferences): "gearshape",
        ]
        for item in menu.items {
            guard let action = item.action, let name = symbols[action] else { continue }
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
            image?.isTemplate = true
            item.image = image
        }
        menu.delegate = self
        statusItem.menu = menu
        updateHotKeyMenuTitles()
    }

    /// 菜单项右侧以次要色显示当前值或快捷键（不使用 keyEquivalent，避免与全局快捷键混淆）。
    static func menuTitle(_ title: String, detail: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 236)]
        let font = NSFont.menuFont(ofSize: 0)
        let text = NSMutableAttributedString(string: title, attributes: [.font: font, .paragraphStyle: style])
        text.append(NSAttributedString(string: "\t" + detail, attributes: [
            .font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style,
        ]))
        return text
    }

    private func setMenuItem(_ item: NSMenuItem?, title: String, detail: String) {
        guard let item else { return }
        item.title = title
        item.attributedTitle = Self.menuTitle(title, detail: detail)
    }

    /// 刷新菜单项右侧的当前值：快捷键、宽度、高度、位置与主题。
    func updateHotKeyMenuTitles() {
        guard let menu = statusItem?.menu else { return }
        let drawer = hotKeyCombo(for: .toggleDrawer).displayString
        let theme = hotKeyCombo(for: .toggleTheme).displayString
        setMenuItem(menu.items.first { $0.action == #selector(toggleDrawer) }, title: "显示/隐藏抽屉", detail: drawer)
        let width = Int(drawerWidth.rounded())
        let widthName = Self.widthPresets.first { $0.width == width }.map { "\($0.title) \(width)" } ?? "自定义 \(width)"
        setMenuItem(menu.items.first { $0.submenu != nil && $0.title.contains("宽度") }, title: "抽屉宽度", detail: widthName)
        setMenuItem(menu.items.first { $0.submenu != nil && $0.title.contains("抽屉高度") }, title: "抽屉高度", detail: "\(Int((maxHeightRatio * 100).rounded()))%")
        setMenuItem(menu.items.first { $0.submenu != nil && $0.title == "抽屉位置" }, title: "抽屉位置", detail: Self.cornerTitles[cornerIndex])
        let themeName: String
        switch themeMode {
        case .auto: themeName = "跟随系统"
        case .light: themeName = "亮色"
        case .dark: themeName = "暗色"
        }
        setMenuItem(menu.items.first { $0.submenu != nil && $0.title.contains("外观主题") }, title: "外观主题", detail: "\(themeName) · \(theme)")
        topBar?.themeButton.toolTip = "切换亮/暗色主题 (\(theme))"
    }

    @objc func toggleHoverToOpen() {
        hoverToOpenEnabled.toggle()
        UserDefaults.standard.set(hoverToOpenEnabled, forKey: "WeReadHoverToOpenEnabled")
        setupHandle()
        notifyPreferencesChanged()
    }

    @objc func togglePageTurnHUD() {
        showPageTurnHUD.toggle()
        UserDefaults.standard.set(showPageTurnHUD, forKey: "WeReadShowPageTurnHUD")
        notifyPreferencesChanged()
    }

    func updatePinMenuItem() {
        guard let item = statusItem.menu?.items.first(where: { $0.action == #selector(togglePin) }) else { return }
        item.title = "固定窗口"
        item.state = isPinned ? .on : .off
    }

    @objc func toggleWheelPageTurn() {
        wheelPageTurnEnabled.toggle()
        UserDefaults.standard.set(wheelPageTurnEnabled, forKey: "WeReadWheelPageTurnEnabled")
        notifyPreferencesChanged()
    }

    @objc func toggleAutoLaunch() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("[WeReadDrawer] 切换开机自启动失败: %@", error.localizedDescription)
        }
        notifyPreferencesChanged()
    }

    var isAutoLaunchEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @objc func setWidthPreset(_ sender: NSMenuItem) {
        setDrawerWidth(CGFloat(sender.tag))
    }

    func setDrawerWidth(_ width: CGFloat) {
        drawerWidth = min(max(width, 380), 1400)
        UserDefaults.standard.set(Double(drawerWidth), forKey: "WeReadDrawerWidth")
        if panel?.isVisible == true {
            updatePanelFrame(animated: true)
        }
        notifyPreferencesChanged()
    }

    @objc func setMaxHeightPreset(_ sender: NSMenuItem) {
        setMaxHeightRatio(CGFloat(sender.tag) / 100.0)
    }

    func setMaxHeightRatio(_ ratio: CGFloat) {
        maxHeightRatio = min(max(ratio, 0.1), 1.0)
        UserDefaults.standard.set(Double(maxHeightRatio), forKey: "WeReadMaxHeightRatio")
        if panel?.isVisible == true {
            updatePanelFrame(animated: true)
        }
        notifyPreferencesChanged()
    }

    @objc func quitApp() { NSApplication.shared.terminate(nil) }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusItem.menu else { return }
        isStatusMenuOpen = true
        updateStatsMenuItem()
        updatePinMenuItem()
        updateHotKeyMenuTitles()
        for item in menu.items {
            switch item.action {
            case #selector(toggleWheelPageTurn): item.state = wheelPageTurnEnabled ? .on : .off
            case #selector(toggleHoverToOpen): item.state = hoverToOpenEnabled ? .on : .off
            case #selector(togglePageTurnHUD): item.state = showPageTurnHUD ? .on : .off
            case #selector(toggleAutoLaunch): item.state = isAutoLaunchEnabled ? .on : .off
            default: break
            }
        }
        if let sub = menu.items.first(where: { $0.submenu != nil && $0.title.contains("宽度") })?.submenu {
            for item in sub.items where item.action == #selector(setWidthPreset(_:)) {
                item.state = abs(drawerWidth - CGFloat(item.tag)) < 1.0 ? .on : .off
            }
        }
        if let corners = statusItem.menu?.items.first(where: { $0.title == "抽屉位置" })?.submenu {
            let selected = (verticalAlignment == .top ? 0 : 2) + (isLeft ? 0 : 1)
            for item in corners.items { item.state = item.tag == selected ? .on : .off }
        }
        if let themeItem = statusItem.menu?.items.first(where: { $0.submenu != nil && $0.title.contains("外观主题") }),
           let sub = themeItem.submenu {
            for item in sub.items {
                switch item.action {
                case #selector(setThemeAuto): item.state = themeMode == .auto ? .on : .off
                case #selector(setThemeLight): item.state = themeMode == .light ? .on : .off
                case #selector(setThemeDark): item.state = themeMode == .dark ? .on : .off
                default: break
                }
            }
        }
        if let heightItem = statusItem.menu?.items.first(where: { $0.submenu != nil && $0.title.contains("抽屉高度") }),
           let sub = heightItem.submenu {
            for item in sub.items {
                if item.action == #selector(setMaxHeightPreset(_:)) {
                    let tagRatio = CGFloat(item.tag) / 100.0
                    item.state = abs(maxHeightRatio - tagRatio) < 0.01 ? .on : .off
                }
            }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === statusItem.menu else { return }
        isStatusMenuOpen = false
    }
}
