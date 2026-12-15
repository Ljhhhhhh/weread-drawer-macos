import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

extension AppDelegate {
    func setupWebView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs

        // 注入去冗余顶部 Header、自适应暗黑模式、4px 浮动滚动条
        let cssClean = WebScriptLoader.source("clean.css")
        let cssB64 = Data(cssClean.utf8).base64EncodedString()
        // atob() 按 Latin-1 解码：需再按 UTF-8 解码，否则 CSS 中的中文会变成乱码。
        let cssJS = "(() => { try { const bytes = Uint8Array.from(atob('" + cssB64 + "'), c => c.charCodeAt(0)); const s = document.createElement('style'); s.textContent = new TextDecoder('utf-8').decode(bytes); document.head.appendChild(s); } catch (e) {} })();"
        let script = WKUserScript(source: cssJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        config.userContentController.addUserScript(WKUserScript(source: Self.readerStateScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        for name in Self.scriptMessageNames {
            config.userContentController.add(self, name: name)
        }

        let toolbarHeight = DrawerTopBarView.height
        var readingBounds = panel.contentView!.bounds
        readingBounds.size.height -= toolbarHeight
        let webView = WeReadWebView(frame: readingBounds, configuration: config)
        self.webView = webView
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webViewURLObservation = webView.observe(\.url, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.updateCatalogButtonVisibility()
                if self?.webView?.isLoading == false {
                    self?.applyReadingFont()
                    self?.syncDrawerSide()
                    self?.scheduleChromeSync()
                }
            }
        }
        webView.isWheelPageTurnEnabled = wheelPageTurnEnabled
        webView.isLeftDrawer = isLeft
        webView.canSwipeToHide = { [weak self] in self?.isPinned == false && self?.isStatusMenuOpen == false }
        webView.onSwipeToHide = { [weak self] in
            guard let self, !self.isPinned else { return }
            self.hideDrawer()
        }
        webView.onUserActivity = { [weak self] in self?.noteReadingActivity() }
        webView.onCatalogOpenChange = { [weak self] open in self?.topBar?.setCatalogOpen(open); self?.updateReadingEligibility() }
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
        
        // 核心：监听鼠标滚轮与触控板手势触发翻页。
        webView.onScrollPage = { [weak self] forward in
            guard let self = self else { return }
            self.flipPage(forward: forward)
            self.pageTurnFeedbackView.show(direction: forward)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        webView.canTurnPage = { [weak self] in
            self?.webView?.url?.path.contains("/web/reader/") == true
        }

        // 始终置于最底层，恢复时也不会遮住顶栏、翻页提示与描边。
        panel.contentView?.addSubview(webView, positioned: .below, relativeTo: nil)
    }

    func loadWeRead() {
        if let url = URL(string: "https://weread.qq.com") { webView?.load(URLRequest(url: url)) }
    }

    func resumeWebView() {
        webViewReleaseTimer?.invalidate()
        webViewReleaseTimer = nil
        webViewReleaseRequest = nil
        guard webView == nil else {
            hideSnapshot = nil
            return
        }
        setupWebView()
        showSnapshotPlaceholder()
        if let url = suspendedURL {
            if let request = Self.readerResumeRequest(for: url) {
                webView?.load(request)
            } else if let navigation = webView?.load(URLRequest(url: url)), !suspendedPosition.isEmpty {
                positionToRestore = (navigation, url, suspendedPosition)
            }
        } else {
            loadWeRead()
        }
        suspendedURL = nil
        suspendedPosition = []
    }

    func syncReaderProgressOnHide(completion: (() -> Void)? = nil) {
        guard let webView, let url = webView.url, Self.readerResumeRequest(for: url) != nil else { completion?(); return }
        let request = UUID()
        webView.readerProgressSync = .syncing(request)
        webView.callAsyncJavaScript(WebScriptLoader.source("sync-reader-progress.js"),
                                    arguments: ["readerURL": url.absoluteString], in: nil, in: .page) { [weak webView] result in
            guard let webView, webView.readerProgressSync == .syncing(request) else { return }
            defer { completion?() }
            if case .success(let value) = result, value as? Bool == true, webView.url == url {
                webView.readerProgressSync = .confirmed
            } else {
                webView.readerProgressSync = .unconfirmed
            }
        }
    }

    func refreshReaderProgress() {
        guard let webView, webView.readerProgressSync == .confirmed, !webView.isLoading, let url = webView.url,
              let request = Self.readerResumeRequest(for: url) else { return }
        webView.readerProgressSync = .idle
        if request.url == url {
            webView.reloadFromOrigin()
        } else {
            webView.load(request)
        }
    }

    static func readerResumeRequest(for url: URL) -> URLRequest? {
        let readerPath = "/web/reader/"
        guard url.scheme == "https", url.host == "weread.qq.com", url.path.hasPrefix(readerPath),
              url.pathComponents.count == 4,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let book = url.lastPathComponent.prefix { $0 != "k" }
        guard !book.isEmpty else { return nil }
        // 去掉章节和段落定位，让微信读书按账号进度打开这本书。
        components.path = readerPath + book
        let query = components.queryItems?.filter { !["offset", "jumpType", "st", "initQuid"].contains($0.name) }
        components.queryItems = query?.isEmpty == false ? query : nil
        components.fragment = nil
        guard let resumeURL = components.url else { return nil }
        return URLRequest(url: resumeURL, cachePolicy: .reloadIgnoringLocalCacheData)
    }

    func scheduleWebViewRelease() {
        webViewReleaseTimer?.invalidate()
        webViewReleaseTimer = nil
        webViewReleaseRequest = nil
        let interval = webViewReleaseInterval
        guard interval > 0 else { return }
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseWebView() }
        }
        webViewReleaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// 释放隐藏中的 WebView；保留 URL、滚动位置与快照，下次打开时以快照垫底。
    func releaseWebView(force: Bool = false) {
        webViewReleaseTimer?.invalidate()
        webViewReleaseTimer = nil
        guard !panel.isVisible, let webView else { return }
        switch webView.readerProgressSync {
        case .syncing, .unconfirmed: return
        case .idle, .confirmed: break
        }
        if force {
            webViewReleaseRequest = nil
            suspendedPosition = []
            discardWebView(webView)
            return
        }
        guard webViewReleaseRequest == nil else { return }
        let request = UUID()
        let url = webView.url
        webViewReleaseRequest = request
        webView.callAsyncJavaScript(Self.readingPositionScript, arguments: ["action": "capture"], in: nil, in: .page) { [weak self, weak webView] result in
            guard let self, self.webViewReleaseRequest == request else { return }
            self.webViewReleaseRequest = nil
            guard let webView, webView === self.webView, !self.panel.isVisible, webView.url == url else { return }
            if case .success(let value) = result, let position = value as? [String: Any] {
                guard position["retain"] as? Bool != true else { return }
                self.suspendedPosition = position["positions"] as? [[Any]] ?? []
            } else if url?.host == "weread.qq.com", url?.path.hasPrefix("/web/reader/") == true, webView.isPaginatedReader {
                return
            }
            self.discardWebView(webView)
        }
    }

    private func discardWebView(_ webView: WeReadWebView) {
        cancelLoadingRecoveryCheck()
        pendingBookSwitch = nil
        suspendedURL = webView.url
        suspendedSnapshot = hideSnapshot
        hideSnapshot = nil
        webViewURLObservation = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        for name in Self.scriptMessageNames {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
        webView.removeFromSuperview()
        self.webView = nil
        positionToRestore = nil
        topBar?.setCatalogOpen(false)
        readingFont.isApplying = false
        updateCatalogButtonVisibility()
    }

    func captureHideSnapshot() {
        guard let webView = webView else { return }
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self = self, !self.panel.isVisible || self.isAnimating else { return }
            self.hideSnapshot = image
        }
    }

    func showSnapshotPlaceholder() {
        guard let image = suspendedSnapshot, let webView = webView else { return }
        suspendedSnapshot = nil
        let imageView = NSImageView(frame: webView.frame)
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignTop
        imageView.autoresizingMask = [.width, .height]
        panel.contentView?.addSubview(imageView, positioned: .above, relativeTo: webView)
        snapshotPlaceholder = imageView
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak imageView] in
            guard let self, let imageView, self.snapshotPlaceholder === imageView else { return }
            self.removeSnapshotPlaceholder()
        }
    }

    func removeSnapshotPlaceholder() {
        guard let imageView = snapshotPlaceholder else { return }
        snapshotPlaceholder = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            imageView.animator().alphaValue = 0
        }, completionHandler: {
            imageView.removeFromSuperview()
        })
    }

    /// 翻页三个分支严格互斥：按钮点击 > 分页键盘事件 > 长滚动。
    func flipPage(forward: Bool) {
        noteReadingActivity()
        webView?.callAsyncJavaScript(Self.flipPageScript, arguments: ["forward": forward], in: nil, in: .page) { _ in }
    }

    static var flipPageScript: String { WebScriptLoader.source("flip-page.js") }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        applyCurrentTheme()
        updateCatalogButtonVisibility()
        applyReadingFont()
        syncDrawerSide()
        guard let position = positionToRestore, position.navigation === navigation else {
            removeSnapshotPlaceholder()
            return
        }
        positionToRestore = nil
        guard webView.url == position.url else { return removeSnapshotPlaceholder() }
        let placeholder = snapshotPlaceholder
        webView.callAsyncJavaScript(Self.readingPositionScript,
            arguments: ["action": "restore", "positions": position.offsets], in: nil, in: .page) { [weak self, weak webView, weak placeholder] _ in
            guard let self, webView === self.webView, self.snapshotPlaceholder === placeholder else { return }
            self.removeSnapshotPlaceholder()
        }
    }

    static var readingPositionScript: String { WebScriptLoader.source("reading-position.js") }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        if positionToRestore?.navigation === navigation { positionToRestore = nil }
        removeSnapshotPlaceholder()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        if positionToRestore?.navigation === navigation { positionToRestore = nil }
        removeSnapshotPlaceholder()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        cancelLoadingRecoveryCheck()
        pendingBookSwitch = nil
        hasReadableContent = false
        recordSessionTime()
        topBar?.setChapterDetail("")
        self.webView?.hasReadingFontOverride = false
        self.webView?.readerProgressSync = .idle
        self.webView?.isCatalogOpen = false
    }

    func cancelLoadingRecoveryCheck() {
        loadingRecoveryTimer?.invalidate()
        loadingRecoveryTimer = nil
        loadingRecoveryRequest = nil
    }

    /// 展开已常驻的阅读页后检测是否长时间卡在微信读书加载态；连续两次确认仍在加载则自动刷新恢复。
    func scheduleLoadingRecoveryCheck(confirming: Bool = false) {
        cancelLoadingRecoveryCheck()
        guard let panel, panel.isVisible, let webView,
              let url = webView.url, url.host == "weread.qq.com", url.path.hasPrefix("/web/reader/") else { return }
        if let last = lastLoadingRecoveryTime, Date().timeIntervalSince(last) < loadingRecoveryCooldown { return }
        let delay = confirming ? loadingRecoveryConfirmDelay : loadingRecoveryInitialDelay
        let request = UUID()
        loadingRecoveryRequest = request
        let timer = Timer(timeInterval: max(0.05, delay), repeats: false) { [weak self, weak webView] _ in
            MainActor.assumeIsolated {
                guard let self, self.loadingRecoveryRequest == request else { return }
                self.loadingRecoveryTimer = nil
                guard let panel = self.panel, panel.isVisible,
                      let webView, webView === self.webView,
                      !webView.isLoading, webView.url == url else {
                    self.loadingRecoveryRequest = nil
                    return
                }
                webView.callAsyncJavaScript(Self.readingPositionScript, arguments: ["action": "isLoading"], in: nil, in: .page) { [weak self, weak webView] result in
                    guard let self, self.loadingRecoveryRequest == request else { return }
                    self.loadingRecoveryRequest = nil
                    guard let panel = self.panel, panel.isVisible,
                          let webView, webView === self.webView,
                          !webView.isLoading, webView.url == url else { return }
                    guard case .success(let value) = result, (value as? Bool) == true else { return }
                    if !confirming {
                        self.scheduleLoadingRecoveryCheck(confirming: true)
                    } else {
                        self.lastLoadingRecoveryTime = Date()
                        NSLog("[WeReadDrawer] 检测到阅读页长时间停留在加载中，自动刷新恢复")
                        webView.reload()
                    }
                }
            }
        }
        loadingRecoveryTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func updateCatalogButtonVisibility() {
        let isReader = webView?.url?.host == "weread.qq.com" && webView?.url?.path.hasPrefix("/web/reader/") == true
        if !isReader {
            hasReadableContent = false
            recordSessionTime()
            webView?.isCatalogOpen = false
            topBar?.setChapterDetail("")
            topBar?.setTitles(book: "", chapter: "")
            topBar?.progress = nil
        }
        catalogButton?.isHidden = !isReader
        catalogButton?.isEnabled = isReader
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "catalogClosed":
            webView?.isCatalogOpen = false
        case "readerState":
            guard message.webView === webView, message.frameInfo.isMainFrame,
                  let body = message.body as? [String: Any],
                  let url = webView?.url, url.host == "weread.qq.com",
                  body["path"] as? String == url.path else { return }
            webView?.isPaginatedReader = body["paginated"] as? Bool ?? true
            webView?.isScrollOverlayActive = body["overlay"] as? Bool ?? false
            let reading = url.path.hasPrefix("/web/reader/") && body["reading"] as? Bool == true
            let detail = body["detail"] as? String ?? ""
            let moved = !detail.isEmpty && detail != topBar?.chapterDetail
            topBar?.setChapterDetail(detail)
            applyPageInfo(body["pageInfo"])
            if reading != hasReadableContent {
                hasReadableContent = reading
                updateReadingEligibility()
            } else if moved { noteReadingActivity() }
            if reading { rememberCurrentBook() }
        default:
            break
        }
    }

    /// 让阅读器状态观察器与主动刷新共用同一套页码和标题读取逻辑。
    static var readerStateScript: String {
        "\(WebScriptLoader.source("reader-state.js"))(() => \(pageInfoScript), \(WebScriptLoader.source("chapter-position.js")));"
    }

    @objc func toggleCatalog() {
        guard let webView = webView else { return }
        guard webView.url?.path.contains("/web/reader/") == true else {
            return
        }
        noteReadingActivity()
        webView.isCatalogOpen.toggle()
        webView.callAsyncJavaScript(Self.catalogScript, arguments: ["action": "toggle"], in: nil, in: .page) { [weak self] result in
            guard let self = self else { return }
            guard case .success(let value) = result, let isOpen = value as? Bool else {
                self.webView?.isCatalogOpen = false
                self.catalogButton?.toolTip = "目录不可用，请刷新阅读页"
                NSLog("[WeReadDrawer] 目录按钮未找到或执行失败")
                return
            }
            self.webView?.isCatalogOpen = isOpen
            self.catalogButton?.toolTip = "当前书籍目录"
        }
    }

    /// 只关闭目录，不隐藏抽屉（分层 Esc 的第一层）。
    func closeCatalog() {
        guard let webView = webView else { return }
        webView.isCatalogOpen = false
        webView.callAsyncJavaScript(Self.catalogScript, arguments: ["action": "close"], in: nil, in: .page) { _ in }
    }

    /// 让目录弹出方向跟随抽屉所在侧。
    func syncDrawerSide() {
        webView?.isLeftDrawer = isLeft
        webView?.callAsyncJavaScript(
            "try { document.documentElement.dataset.drawerSide = side; } catch (e) {}",
            arguments: ["side": isLeft ? "left" : "right"], in: nil, in: .page
        ) { _ in }
    }

    static var catalogScript: String { WebScriptLoader.source("catalog.js") }

    @objc func reloadPage() {
        if webView == nil || deferredLoginLoad { showDrawer() } else { webView?.reload() }
    }

    @objc func goShelf() {
        if let url = URL(string: "https://weread.qq.com/web/shelf") { navigateFromReader(to: url) }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            if let url = navigationAction.request.url {
                if url.host?.contains("qq.com") == true || url.host?.contains("weixin.qq.com") == true {
                    webView.load(navigationAction.request)
                } else { NSWorkspace.shared.open(url) }
            }
        }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        webView.reload()
    }
}
