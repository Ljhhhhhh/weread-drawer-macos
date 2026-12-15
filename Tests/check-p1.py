#!/usr/bin/env python3
"""Automated acceptance tests for Phase P1 (P1-1 through P1-5)."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_harness  # noqa: E402

SWIFT_TEST = r'''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class P1AppDelegate: AppDelegate {}

func makeMouseEvent(window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(
        with: .mouseMoved,
        location: .zero,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 0,
        pressure: 0
    )!
}

func settleAnimation(_ delegate: AppDelegate, timeout: TimeInterval = 1.5) {
    _ = waitUntil(timeout: timeout) { !delegate.isAnimating }
    spinRunLoop(seconds: 0.05)
}

let runner = __TestRunner()

// -------------------------------------------------------------------------
// P1-1: Integrated top bar with persistent controls (shelf, catalog, pin, theme)
// -------------------------------------------------------------------------
runner.run("p1_1_integrated_topbar") {
    let delegate = P1AppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    let root = delegate.panel.contentView
    let shelfBtn = findView(in: root, identifier: "drawer.topbar.shelf") as? NSButton
    let catalogBtn = findView(in: root, identifier: "drawer.topbar.catalog") as? NSButton
    let pinBtn = findView(in: root, identifier: "drawer.topbar.pin") as? NSButton
    let themeBtn = findView(in: root, identifier: "drawer.topbar.theme") as? NSButton

    try expect(shelfBtn != nil, "Missing top bar button with accessibilityIdentifier 'drawer.topbar.shelf'")
    try expect(catalogBtn != nil, "Missing top bar button with accessibilityIdentifier 'drawer.topbar.catalog'")
    try expect(pinBtn != nil, "Missing top bar button with accessibilityIdentifier 'drawer.topbar.pin'")
    try expect(themeBtn != nil, "Missing top bar button with accessibilityIdentifier 'drawer.topbar.theme'")

    // Pin button must toggle isPinned directly
    let initialPinned = delegate.isPinned
    pinBtn!.performClick(nil)
    try expect(delegate.isPinned == !initialPinned, "Clicking drawer.topbar.pin did not toggle isPinned")
    pinBtn!.performClick(nil)
    try expect(delegate.isPinned == initialPinned, "Second click on drawer.topbar.pin did not restore isPinned")

    // Catalog button must be visible on reader page WITHOUT needing corner hover
    if let webView = delegate.webView {
        let html = "<!doctype html><html><body style='background-color: rgb(250, 245, 235);'>Reader</body></html>"
        webView.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/p1topbar")!)
        _ = waitUntil(timeout: 5.0) { !webView.isLoading }
        spinRunLoop(seconds: 0.2)
        try expect(catalogBtn!.isHidden == false, "Catalog button should be persistently visible on reader page without hover")
        try expect(catalogBtn!.isEnabled == true, "Catalog button should be enabled on reader page")
    }
}

// -------------------------------------------------------------------------
// P1-2: Layered Esc (closes catalog first, second Esc hides drawer) + outside click
// -------------------------------------------------------------------------
runner.run("p1_2_layered_esc_and_catalog") {
    let delegate = P1AppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupHandle()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    guard let webView = delegate.webView else {
        throw __TestFailure(message: "webView not initialized")
    }

    let html = """
    <!doctype html>
    <html>
    <body>
        <div id="outsideArea" style="width:200px;height:200px;">Outside</div>
        <div class="readerCatalog" style="display:flex;">
            <div class="readerCatalog_list_item">Chapter 1</div>
        </div>
    </body>
    </html>
    """
    webView.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/p1esc")!)
    _ = waitUntil(timeout: 5.0) { !webView.isLoading }
    spinRunLoop(seconds: 0.15)

    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.panel.isVisible, "Drawer should be visible")

    // Simulate catalog open
    webView.isCatalogOpen = true
    delegate.panel.cancelOperation(nil)
    spinRunLoop(seconds: 0.25)

    try expect(delegate.panel.isVisible && !delegate.isAnimating, "First Esc hid the drawer instead of closing the open catalog")
    try expect(webView.isCatalogOpen == false, "First Esc did not set webView.isCatalogOpen = false")

    // Second Esc hides drawer
    delegate.panel.cancelOperation(nil)
    settleAnimation(delegate)
    try expect(!delegate.panel.isVisible, "Second Esc did not hide the drawer after catalog was closed")
}

// -------------------------------------------------------------------------
// P1-3: Handle hover toggle & anti-misclick vertical center default
// -------------------------------------------------------------------------
runner.run("p1_3_handle_hover_and_position") {
    let delegate = P1AppDelegate()
    UserDefaults.standard.set(false, forKey: "WeReadHoverToOpenEnabled")
    UserDefaults.standard.removeObject(forKey: "WeReadHandleVerticalMode")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupHandle()

    guard let firstHandle = delegate.handles.first,
          let handleView = firstHandle.panel.contentView as? HandleView else {
        throw __TestFailure(message: "HandlePanel/HandleView was not created")
    }

    // 1. Hover-to-open disabled must prevent hover from opening drawer
    let evt = makeMouseEvent(window: firstHandle.panel)
    handleView.mouseEntered(with: evt)
    spinRunLoop(seconds: 0.45)
    try expect(!delegate.panel.isVisible, "Handle hover still opened drawer when WeReadHoverToOpenEnabled = false")
    handleView.mouseExited(with: evt)

    // 2. Default vertical position should be centered along the edge (avoiding screen corners)
    let vis = firstHandle.screen.visibleFrame
    let handleMidY = firstHandle.panel.frame.midY
    let screenMidY = vis.midY
    try expect(
        abs(handleMidY - screenMidY) < 40,
        "Default handle is not vertically centered (handleMidY=\(handleMidY), screenMidY=\(screenMidY))"
    )
}

// -------------------------------------------------------------------------
// P1-4: Active reading sleep settlement & configurable WebView retention
// -------------------------------------------------------------------------
runner.run("p1_4_heartbeat_and_retention") {
    let delegate = P1AppDelegate()
    UserDefaults.standard.set(0.0, forKey: "WeReadTotalReadSeconds")
    UserDefaults.standard.set([String: Double](), forKey: "WeReadDailyReadSeconds")
    UserDefaults.standard.set(45.0, forKey: "WeReadWebViewReleaseMinutes")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupHandle()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.currentSessionStartTime == nil, "An empty drawer must not count as reading")
    delegate.webView?.loadHTMLString("<html><body><div class='readerChapterContent'><p>正文</p></div></body></html>",
                                     baseURL: URL(string: "https://weread.qq.com/web/reader/test")!)
    try expect(waitUntil { delegate.currentSessionStartTime != nil }, "Readable content should start the clock")
    delegate.currentSessionStartTime = Date().addingTimeInterval(-8)

    // System sleep notification must immediately settle active session seconds
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
    spinRunLoop(seconds: 0.15)
    let savedAfterSleep = UserDefaults.standard.double(forKey: "WeReadTotalReadSeconds")
    try expect(
        savedAfterSleep >= 8 && savedAfterSleep < 10,
        "System sleep notification did not settle active reading session (WeReadTotalReadSeconds=\(savedAfterSleep))"
    )

    delegate.hideDrawer()
    settleAnimation(delegate)
}

// -------------------------------------------------------------------------
// P1-5: Configurable PageTurn HUD toggle
// -------------------------------------------------------------------------
runner.run("p1_5_pageturn_hud_toggle") {
    let delegate = P1AppDelegate()
    UserDefaults.standard.set(false, forKey: "WeReadShowPageTurnHUD")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    delegate.pageTurnFeedbackView.show(direction: true)
    spinRunLoop(seconds: 0.08)
    try expect(
        delegate.pageTurnFeedbackView.isHidden == true,
        "PageTurnFeedbackView became visible even though WeReadShowPageTurnHUD = false"
    )
}

runner.run("p1_6_reading_position_after_release") {
    let delegate = P1AppDelegate()
    delegate.setupPanel()
    delegate.setupWebView()

    func scroll(_ expression: String) -> Int? {
        var finished = false
        var value: Int?
        delegate.webView?.evaluateJavaScript(expression) { result, _ in
            value = (result as? NSNumber)?.intValue
            finished = true
        }
        _ = waitUntil(timeout: 1) { finished }
        return value
    }

    let reader = "document.querySelector('.readerChapterContent')"
    let scrollLeft = "\(reader).scrollLeft"
    let html = """
        <!doctype html><div class="readerChapterContent" style="width:250px;overflow:auto">
        <div id="content" style="height:40px"></div></div>
        <script>setTimeout(() => document.querySelector('#content').style.width = '2500px', 600)</script>
        """
    let url = URL(string: "data:text/html;base64," + Data(html.utf8).base64EncodedString())!
    delegate.webView?.load(URLRequest(url: url))
    try expect(waitUntil { scroll("\(reader).scrollWidth") == 2500 }, "Delimited reader did not load")
    try expect(scroll("\(scrollLeft) = 700; \(scrollLeft)") == 700, "Could not position the reader")
    delegate.releaseWebView()
    try expect(waitUntil { delegate.webView == nil }, "Scrollable reader should release")
    delegate.resumeWebView()
    try expect(waitUntil { scroll(scrollLeft) == 700 }, "Restored before the inner reader finished layout")

    let canvas = "<!doctype html><div class='wr_horizontalReader'><canvas></canvas></div>"
    delegate.webView?.loadHTMLString(canvas, baseURL: nil)
    try expect(waitUntil { scroll("document.querySelectorAll('canvas').length") == 1 }, "Canvas reader did not load")
    let retained = delegate.webView
    delegate.releaseWebView()
    try expect(waitUntil { delegate.webViewReleaseRequest == nil }, "Release did not check the page state")
    delegate.resumeWebView()
    try expect(delegate.webView === retained, "Canvas reader should keep its in-memory page")

    // Critical memory pressure (force: true) must still discard a retained canvas reader.
    delegate.releaseWebView(force: true)
    try expect(delegate.webView == nil, "Forced release should discard retained canvas reader")
    delegate.resumeWebView()

    // A horizontal canvas reader stuck in its loading/prerender state must NOT be retained.
    let stuckHTML = """
        <!doctype html>
        <div class="wr_horizontalReader">
            <div class="readerChapterContentLoading" style="width:40px;height:40px"></div>
            <div class="renderTargetContainer" style="display:none"><canvas></canvas></div>
        </div>
        """
    delegate.webView?.loadHTMLString(stuckHTML, baseURL: URL(string: "https://weread.qq.com/web/reader/stuck-test")!)
    try expect(waitUntil { scroll("document.querySelectorAll('.readerChapterContentLoading').length") == 1 }, "Stuck reader fixture did not load")
    delegate.releaseWebView()
    try expect(waitUntil { delegate.webView == nil }, "Stuck loading canvas reader should be released instead of retained")

    // Reopening a stuck loading reader page should automatically recover via reload.
    delegate.setupWebView()
    delegate.loadingRecoveryInitialDelay = 0.08
    delegate.loadingRecoveryConfirmDelay = 0.08
    delegate.loadingRecoveryCooldown = 30
    delegate.webView?.loadHTMLString(stuckHTML, baseURL: URL(string: "https://weread.qq.com/web/reader/stuck-recover")!)
    try expect(waitUntil { scroll("document.querySelectorAll('.readerChapterContentLoading').length") == 1 && delegate.webView?.isLoading == false }, "Recovery fixture did not load")
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(waitUntil(timeout: 2.0) { delegate.lastLoadingRecoveryTime != nil }, "Stuck loading reader did not trigger automatic reload recovery")
    delegate.hideDrawer()
    settleAnimation(delegate)

    // Repeated setupHandle() calls (e.g. screen parameter notifications) must reuse existing HandlePanels.
    delegate.setupHandle()
    let initialHandlePanels = delegate.handles.map { ObjectIdentifier($0.panel) }
    for _ in 0..<5 {
        delegate.setupHandle()
    }
    let reusedHandlePanels = delegate.handles.map { ObjectIdentifier($0.panel) }
    try expect(initialHandlePanels == reusedHandlePanels, "setupHandle() leaked/recreated HandlePanel windows instead of reusing them")
}

final class ReaderResumeTestDelegate: AppDelegate {
    var interceptResumeRequests = false
    var resumeRequests: [URLRequest] = []

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if interceptResumeRequests && action.request.url?.host == "weread.qq.com" {
            resumeRequests.append(action.request)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}

runner.run("p1_7_reader_progress_on_reopen") {
    let delegate = ReaderResumeTestDelegate()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    let olderURL = URL(string: "https://weread.qq.com/web/reader/31a329f0723d447031ae2bfkchapter?offset=700&st=search&wtype=book#old")!
    let expectedURL = URL(string: "https://weread.qq.com/web/reader/31a329f0723d447031ae2bf?wtype=book")!
    let fixture = """
        <!doctype html><div id="app" class="readerChapterContent">Reading page</div>
        <script>
        const app = document.getElementById('app');
        const book = { chapterUid: 1, chapterOffset: 0, updateTime: 100 };
        app.__vue__ = {
            $el: app, $children: [], needReportReadingProgress: true, user: { vid: 1 },
            computeProgressData: () => ({ offset: 700, content: 'Last paragraph', progress: 20 }),
            $store: {
                state: { reader: { bookId: '123', currentChapter: { chapterUid: 1 },
                    chapterContentState: 'DONE', progress: { book } } }, getters: {},
                dispatch: async (action, { progressData }) => {
                    if (action === 'fetchReaderBookRead') book.chapterOffset = progressData.offset;
                }
            }
        };
        window.fetch = async () => ({ ok: true, json: async () => ({ book: { ...book } }) });
        </script>
        """
    delegate.webView?.loadHTMLString(fixture, baseURL: olderURL)
    try expect(waitUntil { delegate.webView?.url == olderURL && delegate.webView?.isLoading == false },
               "Reader fixture did not load")
    delegate.interceptResumeRequests = true

    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.resumeRequests.isEmpty, "Initial opening must not restart the reader")
    delegate.hideDrawer()
    settleAnimation(delegate)
    try expect(waitUntil { delegate.webView?.readerProgressSync == .confirmed }, "Closing should confirm the new reading position before reloading")
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.resumeRequests.map { $0.url } == [expectedURL],
               "Reopening a retained reader should request the book once without the old chapter or offset")
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.resumeRequests.count == 1, "An already visible drawer should not request progress again")

    delegate.hideDrawer()
    settleAnimation(delegate)
    try expect(waitUntil { delegate.webView?.readerProgressSync == .confirmed }, "Closing again should recognize the existing cloud position")
    delegate.releaseWebView(force: true)
    try expect(delegate.webView == nil, "Reader fixture should release")
    delegate.suspendedPosition = [["", 0, 700]]
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.resumeRequests.map { $0.url } == [expectedURL, expectedURL],
               "Recreating the released reader should request the same book")
    try expect(delegate.resumeRequests.last?.cachePolicy == .reloadIgnoringLocalCacheData,
               "Recreating the released reader should bypass the old cached page")
    try expect(delegate.positionToRestore == nil, "Local scrolling must not override WeRead progress")
    delegate.hideDrawer()
    settleAnimation(delegate)
}

runner.run("p1_8_recent_switch_and_drag") {
    let delegate = ReaderResumeTestDelegate()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()
    delegate.setupStatusItem()
    delegate.recentBooks.clear()
    delegate.recentBooks.record(url: URL(string:"https://weread.qq.com/web/reader/defk99?offset=100")!, title: "下一本")
    let source = URL(string:"https://weread.qq.com/web/reader/abc")!
    delegate.webView?.loadHTMLString("<html><title>原书</title><body><p>原书</p></body></html>", baseURL: source)
    try expect(waitUntil { delegate.webView?.url == source && delegate.webView?.isLoading == false }, "reader did not load")
    delegate.interceptResumeRequests = true
    guard let recent = delegate.topBar?.shelfButton.menuProvider?()?.items.first else { throw __TestFailure(message: "missing recent shortcut") }
    delegate.openRecentBook(recent)
    try expect(waitUntil { delegate.resumeRequests.count == 1 && delegate.panel.isVisible }, "choosing a recent book should open the drawer")
    try expect(delegate.resumeRequests.first?.url?.absoluteString == "https://weread.qq.com/web/reader/def", "use clean book URL for account resume")
    settleAnimation(delegate)
    delegate.prepareStatusMenu(delegate.statusMenu!)
    try expect(delegate.statusMenu?.items.first?.title == "收起抽屉", "visible drawer action")
    delegate.isStatusMenuOpen = false
    let screen = delegate.drawerScreen!
    let point = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
    func pushOut() {
        delegate.panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - delegate.panel.frame.width + 120, y: delegate.panel.frame.minY))
        delegate.finishDrawerDrag(at: point)
        settleAnimation(delegate)
    }
    delegate.isPinned = true
    pushOut()
    try expect(delegate.panel.isVisible, "a pinned window must remain open after an outward drag")
    delegate.isPinned = false
    pushOut()
    try expect(!delegate.panel.isVisible, "an outward drag should dismiss an unpinned drawer")
}

runner.finishAndExit()
'''


def check_readme_alignment(root: Path) -> dict:
    """Verify README.md does not advertise unimplemented features."""
    readme = (root / "README.md").read_text(encoding="utf-8")
    sources = "\n".join(p.read_text(encoding="utf-8") for p in test_harness.collect_app_sources(root))

    issues: list[str] = []
    if "PageDown" in readme and "kVK_PageDown" not in sources:
        issues.append("README.md documents ⌥+PageDown shortcut, but kVK_PageDown is not implemented in Sources/")
    if "移出离开收起" in readme:
        if "autoHideTimer" not in sources and "mouseExitHide" not in sources and "drawerExitTimer" not in sources:
            issues.append("README.md documents '移出离开收起', which is not implemented on the drawer panel")
    if "10 * 60" in sources and "WeReadWebViewReleaseMinutes" not in sources:
        issues.append("WebView release delay is still hardcoded to 10 * 60 instead of configurable WeReadWebViewReleaseMinutes")

    if issues:
        return {"id": "p1_5_readme_and_retention_alignment", "passed": False, "message": "; ".join(issues)}
    return {"id": "p1_5_readme_and_retention_alignment", "passed": True, "message": "OK"}


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Phase P1 automated acceptance tests.")
    parser.add_argument("--only", default="", help="Comma-separated case IDs (e.g. p1_1,p1_2)")
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    args = parser.parse_args()

    alias_map = {
        "p1_1": "p1_1_integrated_topbar",
        "p1_2": "p1_2_layered_esc_and_catalog",
        "p1_3": "p1_3_handle_hover_and_position",
        "p1_4": "p1_4_heartbeat_and_retention",
        "p1_5": "p1_5_pageturn_hud_toggle",
        "p1_6": "p1_6_reading_position_after_release",
        "p1_7": "p1_7_reader_progress_on_reopen",
    }
    requested = [tok.strip().lower() for tok in args.only.split(",") if tok.strip()]
    resolved = [alias_map.get(tok, tok) for tok in requested]
    extra = ["--only", ",".join(resolved)] if resolved else []

    result = test_harness.compile_and_run_swift_suite("p1", SWIFT_TEST, extra_args=extra)

    if not requested or "p1_5" in requested or "p1_5_readme_and_retention_alignment" in requested:
        doc_case = check_readme_alignment(test_harness.ROOT)
        result["cases"].append(doc_case)
        result["total"] = len(result["cases"])
        result["passed"] = sum(1 for c in result["cases"] if c["passed"])
        result["failed"] = result["total"] - result["passed"]
        result["status"] = "PASS" if result["failed"] == 0 else "FAIL"

    return test_harness.print_suite_report(result, as_json=args.json)


if __name__ == "__main__":
    raise SystemExit(main())
