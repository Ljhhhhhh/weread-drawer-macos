import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    var statusItem: NSStatusItem!
    var statusMenu: NSMenu?
    var statusMenuPopover: StatusMenuPopover?
    var panel: WeReadPanel!
    var handles: [(screen: NSScreen, panel: HandlePanel)] = []
    var drawerScreen: NSScreen?
    var webView: WeReadWebView?
    var resizeHandle: ResizeHandleView!
    var pageTurnFeedbackView: PageTurnFeedbackView!
    var topBar: DrawerTopBarView?
    var catalogButton: NSButton? { topBar?.catalogButton }
    var edgeLine: DrawerEdgeLineView?
    var snapshotPlaceholder: NSImageView?
    var hideSnapshot: NSImage?
    var suspendedSnapshot: NSImage?
    var memoryPressureSource: DispatchSourceMemoryPressure?
    var systemObservers: [NSObjectProtocol] = []
    var webViewURLObservation: NSKeyValueObservation?
    var webViewReleaseTimer: Timer?
    var webViewReleaseRequest: UUID?
    var loadingRecoveryTimer: Timer?
    var loadingRecoveryRequest: UUID?
    var lastLoadingRecoveryTime: Date?
    var loadingRecoveryInitialDelay: TimeInterval = 1.5
    var loadingRecoveryConfirmDelay: TimeInterval = 3.0
    var loadingRecoveryCooldown: TimeInterval = 30
    var suspendedURL: URL?
    var suspendedPosition: [[Any]] = []
    var positionToRestore: (navigation: WKNavigation, url: URL, offsets: [[Any]])?
    static let minimumDrawerHeight: CGFloat = 400
    var drawerWidth: CGFloat = 520
    var maxHeightRatio: CGFloat = 1.0
    var verticalAlignment: VerticalAlignment = .bottom
    var isLeft = false
    var moveTimer: Timer?
    var isAnimating: Bool = false
    let hotKeys = HotKeyManager()
    var hotKeyCombos: [HotKeyAction: HotKeyCombo] = [:]
    lazy var preferences = PreferencesModel(delegate: self)
    var preferencesWindowController: NSWindowController?
    var themeMode: ThemeMode = .auto
    var isPinned: Bool = false
    var deferredLoginLoad = false

    var wheelPageTurnEnabled = true {
        didSet { webView?.isWheelPageTurnEnabled = wheelPageTurnEnabled }
    }

    var lastReadingActivityTime: Date?
    /// 超过该时长无阅读交互视为空闲，之后的挂机时长不计入统计。
    static let readingIdleTimeout: TimeInterval = 180

    var hoverToOpenEnabled = true {
        didSet { handles.forEach { ($0.panel.contentView as? HandleView)?.hoverOpenEnabled = hoverToOpenEnabled } }
    }

    var handleVerticalMode: HandleVerticalMode = .center
    var handleCustomYRatio: CGFloat = 0.5
    var webViewReleaseMinutes: Double = 45
    /// 隐藏后释放 WebView 的秒数；0 表示永不自动释放。
    var webViewReleaseInterval: TimeInterval { max(0, webViewReleaseMinutes) * 60 }

    var showPageTurnHUD = false {
        didSet { pageTurnFeedbackView?.isHUDEnabled = showPageTurnHUD }
    }

    /// 每日阅读目标（分钟），驱动目标环、目标虚线与达成提示。
    var dailyGoalMinutes = 30
    static let dailyGoalRange = 5...240
    var goalToastEnabled = true
    var goalToastView: GoalToastView?
    var goalCheckTimer: Timer?
    var totalSeconds: TimeInterval = 0
    var openCount: Int = 0
    var dailySeconds: [String: Double] = [:]
    var dailyOpenCounts: [String: Int] = [:]
    var currentSessionStartTime: Date?
    var statsSummaryView: StatsMenuSummaryView?
    var statsWindowController: NSWindowController?
    var isStatusMenuOpen = false {
        didSet { if oldValue != isStatusMenuOpen { updateReadingEligibility() } }
    }
    var hasReadableContent = false
    var countedThisOpening = false
    var recentBooks = RecentBooks()
    var clearedBookID: String?
    var pendingBookSwitch: UUID?
    /// 程序内部临时切换 key window 时（如主题点击）不触发自动隐藏。
    var suppressAutoHide = false
    let readingFont = ReadingFontPreference()
    var readingFontRequest = 0
    let updaterController = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)

    override init() {
        super.init()
        setupSystemObservers()
    }

    deinit {
        systemObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        memoryPressureSource?.cancel()
    }

    /// 休眠、熄屏、锁屏时立即结算阅读时长；内存紧张时提前释放隐藏中的 WebView。
    func setupSystemObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            systemObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settleReadingSession() }
            })
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, !panel.isVisible, self.webView != nil else { return }
                let isCritical = self.memoryPressureSource?.data.contains(.critical) == true
                self.releaseWebView(force: isCritical)
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        loadSavedSettings()
        setupStatusItem()
        setupPanel()
        setupHandle()
        setupWebView()
        setupDrawerControls()
        setupThemeObserver()
        let fontChange = Notification.Name(kCTFontManagerRegisteredFontsChangedNotification as String)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(readingFontsChanged(_:)), name: fontChange, object: nil
        )
        setupGlobalHotKey()
        setupAutoHiding()
        setupScreenObserver()
        let launch = NSAppleEventManager.shared().currentAppleEvent
        let login = launch?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        deferredLoginLoad = login
        if !login {
            loadWeRead()
            showDrawer()
        }
        updaterController.startUpdater()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !panel.isVisible { showDrawer() }
        return true
    }

    func loadSavedSettings() {
        let defaults = UserDefaults.standard
        wheelPageTurnEnabled = defaults.object(forKey: "WeReadWheelPageTurnEnabled") as? Bool ?? true
        hoverToOpenEnabled = defaults.object(forKey: "WeReadHoverToOpenEnabled") as? Bool ?? true
        handleVerticalMode = defaults.string(forKey: "WeReadHandleVerticalMode").flatMap(HandleVerticalMode.init(rawValue:)) ?? .center
        let ratio = defaults.object(forKey: "WeReadHandleCustomYRatio") as? Double ?? 0.5
        handleCustomYRatio = CGFloat(min(max(ratio.isFinite ? ratio : 0.5, 0), 1))
        let minutes = defaults.object(forKey: "WeReadWebViewReleaseMinutes") as? Double ?? 45
        webViewReleaseMinutes = minutes.isFinite && minutes >= 0 ? minutes : 45
        showPageTurnHUD = defaults.object(forKey: "WeReadShowPageTurnHUD") as? Bool ?? false
        let goal = defaults.object(forKey: "WeReadDailyGoalMinutes") as? Int ?? 30
        dailyGoalMinutes = min(max(goal, Self.dailyGoalRange.lowerBound), Self.dailyGoalRange.upperBound)
        goalToastEnabled = defaults.object(forKey: "WeReadGoalToastEnabled") as? Bool ?? true
        for action in HotKeyAction.allCases {
            hotKeyCombos[action] = HotKeyCombo(dictionary: defaults.dictionary(forKey: action.defaultsKey)) ?? action.defaultCombo
        }
        readingFont.layout = ReadingLayout(UserDefaults.standard.dictionary(forKey: ReadingLayout.key) as? [String: Int] ?? [:])
        readingFont.family = UserDefaults.standard.string(forKey: ReadingFontPreference.key) ?? ""
        let saved = UserDefaults.standard.double(forKey: "WeReadDrawerWidth")
        if saved >= 380 && saved <= 1400 { drawerWidth = CGFloat(saved) }
        let savedHeight = UserDefaults.standard.double(forKey: "WeReadMaxHeightRatio")
        if savedHeight > 0 && savedHeight <= 1.0 { maxHeightRatio = CGFloat(savedHeight) }
        if let rawAlign = UserDefaults.standard.string(forKey: "WeReadVerticalAlignment"),
           let savedAlign = VerticalAlignment(rawValue: rawAlign) {
            verticalAlignment = savedAlign
        }
        isLeft = UserDefaults.standard.bool(forKey: "WeReadDrawerLeft")
        totalSeconds = UserDefaults.standard.double(forKey: "WeReadTotalReadSeconds")
        openCount = UserDefaults.standard.integer(forKey: "WeReadTotalOpenCount")
        dailySeconds = UserDefaults.standard.dictionary(forKey: "WeReadDailyReadSeconds") as? [String: Double] ?? [:]
        dailyOpenCounts = UserDefaults.standard.dictionary(forKey: "WeReadDailyOpenCounts") as? [String: Int] ?? [:]
        if let rawMode = UserDefaults.standard.string(forKey: "WeReadThemeMode"),
           let savedMode = ThemeMode(rawValue: rawMode) {
            themeMode = savedMode
        }
    }

    func currentActiveScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        for s in NSScreen.screens {
            if s.frame.contains(mouse) { return s }
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    func setupPanel() {
        let screen = currentActiveScreen()
        let rect = targetFrame(for: screen)
        panel = WeReadPanel(contentRect: rect)
        panel.delegate = self
        panel.minSize = NSSize(width: 380, height: Self.minimumDrawerHeight)
        panel.onEscapePressed = { [weak self] in
            guard let self = self else { return }
            if self.webView?.isCatalogOpen == true {
                self.closeCatalog()
            } else {
                self.hideDrawer()
            }
        }
        panel.onUserActivity = { [weak self] in self?.noteReadingActivity() }
        panel.onResignKey = { [weak self] in
            guard let self = self else { return }
            self.scheduleHideIfNeeded()
        }

        resizeHandle = ResizeHandleView(frame: NSRect(x: 0, y: 0, width: 6, height: rect.height))
        resizeHandle.autoresizingMask = [.height]
        resizeHandle.onResize = { [weak self] deltaX in
            guard let self = self else { return }
            let screen = self.drawerScreen ?? self.currentActiveScreen()
            let vis = screen.visibleFrame
            let newWidth = min(max(self.panel.frame.width + (self.isLeft ? -deltaX : deltaX), 380), min(1400, vis.width * 0.85))
            self.drawerWidth = newWidth
            self.updatePanelFrame(animated: false)
        }
        resizeHandle.onResizeEnded = { [weak self] in
            guard let self = self else { return }
            UserDefaults.standard.set(Double(self.drawerWidth), forKey: "WeReadDrawerWidth")
            self.notifyPreferencesChanged()
        }
        panel.contentView?.addSubview(resizeHandle, positioned: .above, relativeTo: nil)
        let edge = DrawerEdgeLineView(frame: NSRect(x: 0, y: 0, width: 0.5, height: rect.height))
        panel.contentView?.addSubview(edge, positioned: .above, relativeTo: nil)
        edgeLine = edge
        updateResizeEdge()
    }

    func setupHandle() {
        let existingPanels = handles.map(\.panel)
        let screens = NSScreen.screens
        handles = screens.enumerated().map { index, screen in
            let frame = screen.visibleFrame
            let handleWidth: CGFloat = 16
            let handleHeight = min(100.0, frame.height)
            let rect = NSRect(x: isLeft ? frame.minX : frame.maxX - handleWidth, y: handleOriginY(in: frame, height: handleHeight), width: handleWidth, height: handleHeight)
            let handlePanel: HandlePanel
            let handleView: HandleView
            if index < existingPanels.count {
                handlePanel = existingPanels[index]
                handlePanel.setFrame(rect, display: true)
                if let existingView = handlePanel.contentView as? HandleView {
                    handleView = existingView
                    handleView.resetHover()
                } else {
                    handleView = HandleView(frame: NSRect(x: 0, y: 0, width: handleWidth, height: handleHeight))
                    handlePanel.contentView = handleView
                }
            } else {
                handlePanel = HandlePanel(contentRect: rect)
                handleView = HandleView(frame: NSRect(x: 0, y: 0, width: handleWidth, height: handleHeight))
                handlePanel.contentView = handleView
            }
            let open: () -> Void = { [weak self] in self?.showDrawer(on: screen) }
            handleView.onClick = open
            handleView.isLeft = isLeft
            handleView.hoverOpenEnabled = hoverToOpenEnabled
            handleView.toolTip = hoverToOpenEnabled ? "点击或悬停打开；拖动可调整位置" : "点击打开；拖动可调整位置"
            handleView.onDrop = { [weak self] point in self?.handleDropped(at: point) }
            handleView.onHoverOpen = open
            return (screen, handlePanel)
        }
        for unusedPanel in existingPanels.dropFirst(screens.count) {
            if let view = unusedPanel.contentView as? HandleView {
                view.resetHover()
                view.onClick = nil
                view.onDrop = nil
                view.onHoverOpen = nil
            }
            unusedPanel.contentView = nil
            unusedPanel.orderOut(nil)
            unusedPanel.close()
        }
        showHandle()
    }

    /// 默认居中，避开触发角、Dock 与 IDE 底栏；角落模式沿用抽屉的上下位置。
    func handleOriginY(in frame: NSRect, height: CGFloat) -> CGFloat {
        switch handleVerticalMode {
        case .center:
            return frame.midY - height / 2
        case .corner:
            return verticalAlignment == .top ? frame.maxY - height : frame.minY
        case .custom:
            return frame.minY + (frame.height - height) * handleCustomYRatio
        }
    }

    /// 拖动把手：左右与抽屉角落按松手位置吸附；非角落模式下记住松手时的垂直位置。
    func handleDropped(at point: NSPoint) {
        guard !isAnimating else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? drawerScreen ?? currentActiveScreen()
        if handleVerticalMode != .corner {
            let vis = screen.visibleFrame
            let height = min(100.0, vis.height)
            let ratio = vis.height > height ? (point.y - height / 2 - vis.minY) / (vis.height - height) : 0.5
            handleCustomYRatio = min(max(ratio, 0), 1)
            handleVerticalMode = .custom
            UserDefaults.standard.set(Double(handleCustomYRatio), forKey: "WeReadHandleCustomYRatio")
            UserDefaults.standard.set(handleVerticalMode.rawValue, forKey: "WeReadHandleVerticalMode")
        }
        snapDrawer(at: point)
    }

    func setHandleVerticalMode(_ mode: HandleVerticalMode) {
        handleVerticalMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "WeReadHandleVerticalMode")
        setupHandle()
        notifyPreferencesChanged()
    }

    func setWebViewReleaseMinutes(_ minutes: Double) {
        webViewReleaseMinutes = max(0, minutes)
        UserDefaults.standard.set(webViewReleaseMinutes, forKey: "WeReadWebViewReleaseMinutes")
        if panel?.isVisible == false, webView != nil { scheduleWebViewRelease() }
        notifyPreferencesChanged()
    }

    func setupScreenObserver() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            let screen = NSScreen.screens.first { $0 == self.drawerScreen } ?? self.currentActiveScreen()
            self.drawerScreen = screen
            if self.panel.isVisible {
                self.updatePanelFrame(animated: false)
            }
            self.setupHandle()
        }
    }

    func setupDrawerControls() {
        let toolbarHeight = DrawerTopBarView.height
        let bounds = panel.contentView!.bounds
        var readingBounds = bounds
        readingBounds.size.height -= toolbarHeight
        let bar = DrawerTopBarView(frame: NSRect(x: 0, y: readingBounds.height, width: bounds.width, height: toolbarHeight), target: self)
        bar.autoresizingMask = [.width, .minYMargin]
        bar.dragView.onDrop = { [weak self] point in
            guard let self = self else { return }
            self.finishDrawerDrag(at: point)
        }
        bar.shelfButton.toolTip = "回到书架，右键切换最近阅读"
        bar.shelfButton.menuProvider = { [weak self] in
            guard let self, !self.recentBooks.books.isEmpty else { return nil }
            return self.recentMenu()
        }
        bar.setPinned(isPinned)
        bar.setDark(isEffectiveDark())
        panel.contentView?.addSubview(bar, positioned: .below, relativeTo: resizeHandle)
        topBar = bar
        pageTurnFeedbackView = PageTurnFeedbackView(frame: readingBounds)
        pageTurnFeedbackView.autoresizingMask = [.width, .height]
        pageTurnFeedbackView.isHUDEnabled = showPageTurnHUD
        panel.contentView?.addSubview(pageTurnFeedbackView, positioned: .below, relativeTo: bar)
        let toast = GoalToastView(frame: readingBounds)
        toast.autoresizingMask = [.width, .height]
        panel.contentView?.addSubview(toast, positioned: .above, relativeTo: pageTurnFeedbackView)
        goalToastView = toast
        updateCatalogButtonVisibility()
    }

    func hotKeyCombo(for action: HotKeyAction) -> HotKeyCombo {
        hotKeyCombos[action] ?? action.defaultCombo
    }

    func setupGlobalHotKey() {
        hotKeys.onHotKey = { [weak self] action in
            switch action {
            case .toggleDrawer: self?.toggleDrawer()
            case .toggleTheme: self?.toggleThemeMode()
            }
        }
        for action in HotKeyAction.allCases {
            let combo = hotKeyCombo(for: action)
            if case .failure(let error) = hotKeys.register(combo, for: action) {
                NSLog("[WeReadDrawer] 注册全局快捷键 %@ 失败: %@", combo.displayString, error.message)
            }
        }
        updateHotKeyMenuTitles()
    }

    /// 修改快捷键：注册成功才持久化；失败时保留原快捷键并返回提示文案。
    @discardableResult
    func updateHotKey(_ combo: HotKeyCombo, for action: HotKeyAction) -> String? {
        if case .failure(let error) = hotKeys.register(combo, for: action) {
            notifyPreferencesChanged()
            return error.message
        }
        hotKeyCombos[action] = combo
        UserDefaults.standard.set(combo.dictionary, forKey: action.defaultsKey)
        updateHotKeyMenuTitles()
        notifyPreferencesChanged()
        return nil
    }

    func targetFrame(for screen: NSScreen, width: CGFloat? = nil) -> NSRect {
        let vis = screen.visibleFrame
        let w = min(width ?? drawerWidth, vis.width)
        let effectiveHeight = min(vis.height, max(Self.minimumDrawerHeight, vis.height * maxHeightRatio))
        let y = (verticalAlignment == .top) ? (vis.maxY - effectiveHeight) : vis.minY
        return NSRect(x: isLeft ? vis.minX : vis.maxX - w, y: y, width: w, height: effectiveHeight)
    }

    func updatePanelFrame(animated: Bool = false) {
        guard panel != nil else { return }
        let screen = drawerScreen ?? currentActiveScreen()
        let frame = targetFrame(for: screen)
        updateResizeEdge()
        if animated {
            panel.animator().setFrame(frame, display: true)
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    func updateResizeEdge() {
        let width = panel.contentView!.bounds.width
        resizeHandle.frame.origin.x = isLeft ? width - 6 : 0
        resizeHandle.autoresizingMask = isLeft ? [.minXMargin, .height] : [.maxXMargin, .height]
        if let edgeLine {
            edgeLine.frame = NSRect(x: isLeft ? width - 0.5 : 0, y: 0, width: 0.5, height: panel.contentView!.bounds.height)
            edgeLine.autoresizingMask = isLeft ? [.minXMargin, .height] : [.maxXMargin, .height]
        }
    }

    @objc func setCorner(_ sender: NSMenuItem) {
        setCorner(index: sender.tag)
    }

    /// 0 左上、1 右上、2 左下、3 右下。
    func setCorner(index: Int) {
        guard !isAnimating, (0..<4).contains(index) else { return }
        isLeft = index % 2 == 0
        verticalAlignment = index < 2 ? .top : .bottom
        saveCorner()
    }

    var cornerIndex: Int { (verticalAlignment == .top ? 0 : 2) + (isLeft ? 0 : 1) }

    func finishDrawerDrag(at point: NSPoint) {
        moveTimer?.invalidate()
        guard !isAnimating else { return }
        if let screen = drawerScreen, !isPinned, screen.frame.contains(point) {
            let rect = panel.frame, visible = screen.visibleFrame
            let overflow = isLeft ? visible.minX - rect.minX : rect.maxX - visible.maxX
            if overflow >= min(96, rect.width * 0.18) {
                hideDrawer()
                return
            }
        }
        snapDrawer(at: point, windowFrame: panel.frame)
    }

    func snapDrawer(at point: NSPoint, windowFrame: NSRect? = nil) {
        guard !isAnimating else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? drawerScreen ?? currentActiveScreen()
        drawerScreen = screen
        let center = windowFrame.map { NSPoint(x: $0.midX, y: $0.midY) } ?? point
        isLeft = center.x < screen.visibleFrame.midX
        // A full-height window centered on screen has no vertical preference.
        if windowFrame == nil || abs(center.y - screen.visibleFrame.midY) > 1 {
            verticalAlignment = center.y >= screen.visibleFrame.midY ? .top : .bottom
        }
        saveCorner()
    }

    func saveCorner() {
        UserDefaults.standard.set(isLeft, forKey: "WeReadDrawerLeft")
        UserDefaults.standard.set(verticalAlignment.rawValue, forKey: "WeReadVerticalAlignment")
        updatePanelFrame()
        setupHandle()
        syncDrawerSide()
        notifyPreferencesChanged()
    }

    @objc func toggleDrawer() {
        if panel.isVisible { hideDrawer() } else { showDrawer() }
    }

    func showDrawer(on requestedScreen: NSScreen? = nil) {
        guard !isAnimating else { return }
        resumeWebView()
        if webView?.url == nil, webView?.isLoading == false, deferredLoginLoad {
            deferredLoginLoad = false
            loadWeRead()
        }
        let screen = requestedScreen ?? currentActiveScreen()
        guard !panel.isVisible || drawerScreen != screen else {
            noteReadingActivity()
            return
        }
        drawerScreen = screen
        if !panel.isVisible {
            refreshReaderProgress()
            countedThisOpening = false
            clearedBookID = nil
            updateStatsMenuSummary()
        }
        let visible = screen.visibleFrame
        let target = targetFrame(for: screen)
        let offscreen = NSRect(x: isLeft ? visible.minX - target.width : visible.maxX, y: target.minY, width: target.width, height: target.height)

        updateResizeEdge()
        panel.setFrame(offscreen, display: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        showHandle()

        isAnimating = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            self?.isAnimating = false
            self?.applyCurrentTheme()
            self?.updateReadingEligibility()
            self?.startGoalChecks()
            self?.scheduleLoadingRecoveryCheck()
        })
    }

    func hideDrawer() {
        guard !isAnimating && panel.isVisible else { return }
        // 用户收起优先于尚在等待同步的换书操作，避免回调再次展开抽屉。
        if pendingBookSwitch == nil { syncReaderProgressOnHide() }
        pendingBookSwitch = nil
        saveVerticalAlignment()
        recordSessionTime()
        stopGoalChecks()
        cancelLoadingRecoveryCheck()
        captureHideSnapshot()
        drawerWidth = panel.frame.width
        UserDefaults.standard.set(Double(drawerWidth), forKey: "WeReadDrawerWidth")

        let screen = drawerScreen ?? currentActiveScreen()
        let visible = screen.visibleFrame
        let current = panel.frame
        let offscreen = NSRect(x: isLeft ? visible.minX - current.width : visible.maxX, y: current.minY, width: current.width, height: current.height)

        isAnimating = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(offscreen, display: true)
        }, completionHandler: { [weak self] in
            guard let self = self else { return }
            self.panel.orderOut(nil)
            self.handles.forEach { ($0.panel.contentView as? HandleView)?.suppressHoverAfterHide() }
            self.isAnimating = false
            self.scheduleWebViewRelease()
            self.showHandle()
        })
    }

    func showHandle() {
        for handle in handles {
            if panel.isVisible && handle.screen == drawerScreen {
                (handle.panel.contentView as? HandleView)?.resetHover()
                handle.panel.orderOut(nil)
            } else {
                handle.panel.orderFrontRegardless()
            }
        }
    }

    // 留在类主体中：测试与子类需要覆写它。
    func applyCurrentTheme() {
        // 整个应用（偏好设置、统计等窗口）跟随所选主题；「跟随系统」时交还系统决定。
        NSApp.appearance = themeMode == .auto ? nil : NSAppearance(named: themeMode == .dark ? .darkAqua : .aqua)
        statusMenuPopover?.appearance = NSApp.appearance
        let dark = isEffectiveDark()
        panel.appearance = dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
        webView?.appearance = panel.appearance
        let fallback = DesignTokens.paper
        panel.backgroundColor = fallback
        topBar?.barColor = fallback
        topBar?.setDark(dark)
        edgeLine?.lineColor = DesignTokens.edgeStroke
        scheduleChromeSync()

        // 纯粹调用微信读书官方自带的切换机制，不添加任何自定义 CSS 覆写
        applyWebTheme(dark: dark)
    }

    func setupAutoHiding() {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.scheduleHideIfNeeded()
        }
    }

    func scheduleHideIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.panel.isVisible, !self.isPinned, !self.isStatusMenuOpen, !self.suppressAutoHide else { return }
            let mouse = NSEvent.mouseLocation
            if self.panel.frame.contains(mouse) || self.handles.contains(where: { $0.panel.isVisible && $0.panel.frame.contains(mouse) }) { return }
            for controller in [self.statsWindowController, self.preferencesWindowController] {
                if let window = controller?.window, window.isVisible, window.frame.contains(mouse) { return }
            }
            self.hideDrawer()
        }
    }

    @objc func togglePin() {
        isPinned.toggle()
        updatePinMenuItem()
        topBar?.setPinned(isPinned)
    }

    static let scriptMessageNames = ["catalogClosed", "readerState"]

    func applicationWillTerminate(_ notification: Notification) {
        recordSessionTime()
        hotKeys.unregisterAll()
    }

    func windowWillMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel, !isAnimating else { return }
        moveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            guard let self = self else { return }
            self.finishDrawerDrag(at: NSEvent.mouseLocation)
        }
        moveTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        let screen = drawerScreen ?? window.screen ?? currentActiveScreen()
        saveVerticalAlignment()
        maxHeightRatio = min(1, window.frame.height / screen.visibleFrame.height)
        drawerWidth = window.frame.width
        UserDefaults.standard.set(Double(maxHeightRatio), forKey: "WeReadMaxHeightRatio")
        UserDefaults.standard.set(Double(drawerWidth), forKey: "WeReadDrawerWidth")
        updatePanelFrame()
        notifyPreferencesChanged()
    }

    func saveVerticalAlignment() {
        let visible = (drawerScreen ?? panel.screen ?? currentActiveScreen()).visibleFrame
        let bottomGap = abs(panel.frame.minY - visible.minY)
        let topGap = abs(panel.frame.maxY - visible.maxY)
        // Full-height windows do not indicate a preferred edge.
        guard abs(bottomGap - topGap) > 1 else { return }
        verticalAlignment = bottomGap < topGap ? .bottom : .top
        UserDefaults.standard.set(verticalAlignment.rawValue, forKey: "WeReadVerticalAlignment")
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if closingWindow === statsWindowController?.window {
            closingWindow.contentView = nil
            statsWindowController = nil
        } else if closingWindow === preferencesWindowController?.window {
            hotKeys.setSuspended(false)
            closingWindow.contentView = nil
            preferencesWindowController = nil
        }
        updateReadingEligibility()
    }
}
