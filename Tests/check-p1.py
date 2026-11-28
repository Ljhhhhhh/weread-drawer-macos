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
    spinRunLoop(seconds: 1.15)

    // System sleep notification must immediately settle active session seconds
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
    spinRunLoop(seconds: 0.15)
    let savedAfterSleep = UserDefaults.standard.double(forKey: "WeReadTotalReadSeconds")
    try expect(
        savedAfterSleep >= 0.9,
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
