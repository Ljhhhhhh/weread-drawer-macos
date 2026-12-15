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
        appMenu.addItem(withTitle: "刷新页面", action: #selector(reloadPage), keyEquivalent: "r").target = self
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
            button.target = self
            button.action = #selector(toggleStatusMenu)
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
        statsSummaryView = StatsMenuSummaryView(frame: .zero)

        menu.addItem(NSMenuItem(title: "继续阅读", action: #selector(toggleDrawer), keyEquivalent: ""))
        let pinItem = NSMenuItem(title: "固定窗口", action: #selector(togglePin), keyEquivalent: "")
        pinItem.state = isPinned ? .on : .off
        menu.addItem(pinItem)

        menu.addItem(NSMenuItem.separator())
        let layout = NSMenu(title: "窗口布局")
        let widthMenu = NSMenu()
        for preset in Self.widthPresets {
            let item = NSMenuItem(title: "\(preset.title) (\(preset.width) pt)", action: #selector(setWidthPreset(_:)), keyEquivalent: "")
            item.tag = preset.width
            widthMenu.addItem(item)
        }
        let widthItem = NSMenuItem(title: "抽屉宽度", action: nil, keyEquivalent: "")
        widthItem.submenu = widthMenu
        layout.addItem(widthItem)

        let heightMenu = NSMenu()
        for preset in Self.heightPresets {
            let item = NSMenuItem(title: preset.percent == 100 ? "全屏高度 (100%)" : preset.title, action: #selector(setMaxHeightPreset(_:)), keyEquivalent: "")
            item.tag = preset.percent
            heightMenu.addItem(item)
        }
        let heightItem = NSMenuItem(title: "抽屉高度", action: nil, keyEquivalent: "")
        heightItem.submenu = heightMenu
        layout.addItem(heightItem)

        let cornerItem = NSMenuItem(title: "抽屉位置", action: nil, keyEquivalent: "")
        let cornerMenu = NSMenu()
        for (tag, title) in Self.cornerTitles.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(setCorner(_:)), keyEquivalent: "")
            item.tag = tag
            item.target = self
            cornerMenu.addItem(item)
        }
        cornerItem.submenu = cornerMenu
        layout.addItem(cornerItem)

        let themeItem = NSMenuItem(title: "阅读外观", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        themeMenu.addItem(NSMenuItem(title: "跟随系统", action: #selector(setThemeAuto), keyEquivalent: ""))
        themeMenu.addItem(NSMenuItem(title: "亮色模式", action: #selector(setThemeLight), keyEquivalent: ""))
        themeMenu.addItem(NSMenuItem(title: "暗色模式", action: #selector(setThemeDark), keyEquivalent: ""))
        themeMenu.addItem(.separator())
        themeMenu.addItem(withTitle: "字体与排版…", action: #selector(openReadingFontPicker), keyEquivalent: "")
        themeMenu.addItem(withTitle: "刷新页面", action: #selector(reloadPage), keyEquivalent: "r")
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)
        menu.addItem(withTitle: "窗口布局", action: nil, keyEquivalent: "").submenu = layout

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "回到书架", action: #selector(goShelf), keyEquivalent: ""))
        menu.addItem(withTitle: "最近阅读", action: nil, keyEquivalent: "").submenu = recentMenu()
        menu.addItem(NSMenuItem(title: "阅读统计…", action: #selector(openStatsDashboard), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "偏好设置…", action: #selector(openPreferences), keyEquivalent: ","))
        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        updateItem.target = updaterController
        menu.addItem(updateItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q"))
        for item in menu.items + (menu.items + layout.items).flatMap({ $0.submenu?.items ?? [] }) {
            if item.action != nil && item.target == nil { item.target = self }
        }
        statusMenu = menu
        updateHotKeyMenuTitles()
    }

    @objc private func toggleStatusMenu() {
        if statusMenuPopover?.isShown == true {
            statusMenuPopover?.close()
            return
        }
        guard let button = statusItem.button, let menu = statusMenu, let summary = statsSummaryView else { return }
        prepareStatusMenu(menu)
        menu.update()
        let popover = StatusMenuPopover(menu: menu, summary: summary) { [weak self] in
            self?.isStatusMenuOpen = false
        }
        summary.onClick = { [weak self, weak popover] in
            popover?.close()
            self?.openStatsDashboard()
        }
        statusMenuPopover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if !popover.isShown { isStatusMenuOpen = false }
    }

    /// 刷新菜单项右侧的当前值：快捷键、宽度、高度、位置与主题。
    func updateHotKeyMenuTitles() {
        guard let menu = statusMenu else { return }
        let drawer = hotKeyCombo(for: .toggleDrawer).displayString
        let theme = hotKeyCombo(for: .toggleTheme).displayString
        menu.items.first { $0.action == #selector(toggleDrawer) }?.representedObject = drawer
        menu.items.first { $0.action == #selector(toggleDrawer) }?.title = panel?.isVisible == true ? "收起抽屉" : "继续阅读"
        let themeName: String
        switch themeMode {
        case .auto: themeName = "跟随系统"
        case .light: themeName = "亮色"
        case .dark: themeName = "暗色"
        }
        menu.items.first { $0.title == "阅读外观" }?.representedObject = "\(themeName) · \(theme)"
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
        guard let item = statusMenu?.items.first(where: { $0.action == #selector(togglePin) }) else { return }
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

    func prepareStatusMenu(_ menu: NSMenu) {
        isStatusMenuOpen = true
        updateStatsMenuSummary()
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
        if let recent = menu.item(withTitle: "最近阅读") {
            recent.isHidden = recentBooks.books.isEmpty
            recent.submenu = recentMenu()
        }
        let layoutItem = menu.item(withTitle: "窗口布局")
        layoutItem?.representedObject = "\(Int(drawerWidth.rounded())) pt · \(Int((maxHeightRatio * 100).rounded()))%"
        let layout = layoutItem?.submenu
        if let sub = layout?.item(withTitle: "抽屉宽度")?.submenu {
            for item in sub.items where item.action == #selector(setWidthPreset(_:)) {
                item.state = Int(drawerWidth.rounded()) == item.tag ? .on : .off
            }
        }
        if let corners = layout?.item(withTitle: "抽屉位置")?.submenu {
            let selected = (verticalAlignment == .top ? 0 : 2) + (isLeft ? 0 : 1)
            for item in corners.items { item.state = item.tag == selected ? .on : .off }
        }
        if let sub = menu.items.first(where: { $0.title == "阅读外观" })?.submenu {
            for item in sub.items {
                switch item.action {
                case #selector(setThemeAuto): item.state = themeMode == .auto ? .on : .off
                case #selector(setThemeLight): item.state = themeMode == .light ? .on : .off
                case #selector(setThemeDark): item.state = themeMode == .dark ? .on : .off
                default: break
                }
            }
        }
        if let sub = layout?.item(withTitle: "抽屉高度")?.submenu {
            for item in sub.items {
                if item.action == #selector(setMaxHeightPreset(_:)) {
                    item.state = Int((maxHeightRatio * 100).rounded()) == item.tag ? .on : .off
                }
            }
        }
    }
}
