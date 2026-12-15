#!/usr/bin/env python3
"""Automated acceptance tests for Phase P0 (P0-1 through P0-4)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_harness  # noqa: E402

SWIFT_TEST = r'''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class P0AppDelegate: AppDelegate {}

func makeMouseEvent(type: NSEvent.EventType = .mouseMoved, window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(
        with: type,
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

func makeScrollEvent(
    deltaY: Int32,
    deltaX: Int32 = 0,
    continuous: Bool,
    phase: Int64 = 0,
    momentumPhase: Int64 = 0
) -> NSEvent {
    let units: CGScrollEventUnit = continuous ? .pixel : .line
    let cg = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: deltaY, wheel2: deltaX, wheel3: 0)!
    cg.setIntegerValueField(CGEventField(rawValue: 88)!, value: continuous ? 1 : 0) // kCGScrollWheelEventIsContinuous
    cg.setIntegerValueField(CGEventField(rawValue: 99)!, value: phase)             // kCGScrollWheelEventScrollPhase
    cg.setIntegerValueField(CGEventField(rawValue: 123)!, value: momentumPhase)    // kCGScrollWheelEventMomentumPhase
    return NSEvent(cgEvent: cg)!
}

func settleAnimation(_ delegate: AppDelegate, timeout: TimeInterval = 1.5) {
    _ = waitUntil(timeout: timeout) { !delegate.isAnimating }
    spinRunLoop(seconds: 0.05)
}

let runner = __TestRunner()

// -------------------------------------------------------------------------
// P0-1: Menu open suppresses auto-hide, syncs width checkmarks, cleans keyEquivalents
// -------------------------------------------------------------------------
runner.run("p0_1_menu_autohide_and_sync") {
    let delegate = P0AppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupHandle()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    guard let menu = delegate.statusMenu else {
        throw __TestFailure(message: "statusMenu is nil")
    }

    // 1. Conflicting keyEquivalents on status bar items must be removed
    for item in menu.items {
        if item.action == #selector(AppDelegate.toggleDrawer) {
            try expect(item.keyEquivalent.isEmpty, "toggleDrawer menu item should not show conflicting ⌘\(item.keyEquivalent) alongside (⌥+S)")
        }
        if item.action == #selector(AppDelegate.togglePin) {
            try expect(item.keyEquivalent.isEmpty, "togglePin menu item should not show conflicting ⌘\(item.keyEquivalent)")
        }
    }

    // 2. Width preset checkmarks must sync on prepareStatusMenu
    delegate.drawerWidth = 680
    delegate.prepareStatusMenu(menu)
    if let widthSub = menu.item(withTitle: "窗口布局")?.submenu?.item(withTitle: "抽屉宽度")?.submenu {
        let item680 = widthSub.items.first { $0.tag == 680 }
        let item520 = widthSub.items.first { $0.tag == 520 }
        try expect(item680?.state == .on, "Expected 680px width preset to be checked (.on) in prepareStatusMenu")
        try expect(item520?.state == .off, "Expected 520px width preset to be unchecked (.off) in prepareStatusMenu")
    } else {
        throw __TestFailure(message: "Could not find width preset submenu")
    }
    delegate.isStatusMenuOpen = false

    // 3. Opening status menu while drawer is visible & unpinned must NOT auto-hide drawer
    delegate.isPinned = false
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.panel.isVisible, "Drawer failed to become visible")

    delegate.prepareStatusMenu(menu)
    delegate.panel.resignKey()
    spinRunLoop(seconds: 0.35)
    try expect(delegate.panel.isVisible && !delegate.isAnimating, "Drawer auto-hid while status menu was open (resignKey during prepareStatusMenu)")

    delegate.isStatusMenuOpen = false
    delegate.hideDrawer()
    settleAnimation(delegate)
}

// -------------------------------------------------------------------------
// P0-2: toggleThemeMode (⌥+T) keeps themeMode, UserDefaults, panel.appearance in sync
// -------------------------------------------------------------------------
runner.run("p0_2_theme_toggle_sync") {
    let delegate = P0AppDelegate()
    UserDefaults.standard.set("light", forKey: "WeReadThemeMode")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    guard let webView = delegate.webView else {
        throw __TestFailure(message: "webView was not initialized")
    }

    let html = """
    <!doctype html>
    <html>
    <body class="wr_whiteTheme">
        <div class="readerControls">
            <button class="readerControls_item dark" onclick="document.body.classList.toggle('wr_whiteTheme')">Dark</button>
        </div>
    </body>
    </html>
    """
    webView.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/p0theme")!)
    let loaded = waitUntil(timeout: 5.0) { !webView.isLoading }
    try expect(loaded, "Fixture HTML failed to load")
    spinRunLoop(seconds: 0.15)

    delegate.setThemeLight()
    spinRunLoop(seconds: 0.15)
    try expect(delegate.themeMode == .light, "Initial themeMode should be .light")

    delegate.toggleThemeMode()
    spinRunLoop(seconds: 0.25)

    try expect(delegate.themeMode == .dark, "toggleThemeMode() did not update themeMode to .dark (still \(delegate.themeMode.rawValue))")
    try expect(UserDefaults.standard.string(forKey: "WeReadThemeMode") == "dark", "toggleThemeMode() did not persist WeReadThemeMode = dark")
    try expect(delegate.panel.appearance?.name == .darkAqua, "panel.appearance was not updated to .darkAqua after toggleThemeMode()")

    delegate.toggleThemeMode()
    spinRunLoop(seconds: 0.25)
    try expect(delegate.themeMode == .light, "Second toggleThemeMode() did not restore themeMode to .light")
    try expect(delegate.panel.appearance?.name == .aqua, "panel.appearance was not restored to .aqua")
}

// -------------------------------------------------------------------------
// P0-3: Trackpad momentum filtering, wheel toggle, and flipPage single-action dispatch
// -------------------------------------------------------------------------
runner.run("p0_3_scroll_and_flippage") {
    let delegate = P0AppDelegate()
    UserDefaults.standard.set(true, forKey: "WeReadWheelPageTurnEnabled")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    guard let webView = delegate.webView else {
        throw __TestFailure(message: "webView was not initialized")
    }

    var pageTurnCount = 0
    webView.canTurnPage = { true }
    webView.onScrollPage = { _ in pageTurnCount += 1 }

    // 1. Pure momentum scroll event must NOT turn page
    let momentumEvent = makeScrollEvent(deltaY: -60, continuous: true, phase: 0, momentumPhase: 2)
    try expect(!momentumEvent.momentumPhase.isEmpty, "Internal test error: momentumPhase should be non-empty")
    webView.scrollWheel(with: momentumEvent)
    try expect(pageTurnCount == 0, "Trackpad momentum scroll falsely triggered page turn (\(pageTurnCount))")

    // 2. Real finger gesture turns page once, trailing momentum after >0.25s must NOT turn again
    let began = makeScrollEvent(deltaY: -50, continuous: true, phase: 1, momentumPhase: 0)
    webView.scrollWheel(with: began)
    try expect(pageTurnCount == 1, "Real finger trackpad gesture should trigger 1 page turn (got \(pageTurnCount))")
    spinRunLoop(seconds: 0.28)
    webView.scrollWheel(with: momentumEvent)
    try expect(pageTurnCount == 1, "Trailing momentum scroll after 0.28s triggered duplicate page turn (got \(pageTurnCount))")

    var swipes = 0
    webView.onSwipeToHide = { swipes += 1 }
    let horizontal = makeScrollEvent(deltaY: 1, deltaX: 120, continuous: true, phase: 1)
    webView.isLeftDrawer = !horizontal.isDirectionInvertedFromDevice
    webView.scrollWheel(with: horizontal)
    try expect(swipes == 1 && pageTurnCount == 1, "Outward swipe should dismiss once without turning pages")
    webView.isCatalogOpen = true
    webView.scrollWheel(with: horizontal)
    webView.isCatalogOpen = false
    delegate.isPinned = true
    webView.scrollWheel(with: horizontal)
    delegate.isPinned = false
    webView.isLeftDrawer.toggle()
    webView.scrollWheel(with: horizontal)
    try expect(swipes == 1, "Ignore swipes in the catalog, when pinned, and in the wrong direction")

    // 3. Setting WeReadWheelPageTurnEnabled = false must disable wheel page turn
    UserDefaults.standard.set(false, forKey: "WeReadWheelPageTurnEnabled")
    delegate.loadSavedSettings()
    let prevCount = pageTurnCount
    let lineWheel = makeScrollEvent(deltaY: -5, continuous: false)
    spinRunLoop(seconds: 0.35)
    webView.scrollWheel(with: lineWheel)
    try expect(pageTurnCount == prevCount, "Wheel page turn still fired when WeReadWheelPageTurnEnabled = false")

    // 4. flipPage on horizontal reader without button must NOT both dispatch ArrowRight AND scrollBy
    let fixture = """
    <!doctype html>
    <html>
    <body style="height: 4000px; margin: 0;">
        <div class="wr_horizontalReader">Horizontal Reader</div>
        <script>
            window.__keys = [];
            document.addEventListener('keydown', e => window.__keys.push(e.key));
        </script>
    </body>
    </html>
    """
    webView.loadHTMLString(fixture, baseURL: URL(string: "https://weread.qq.com/web/reader/p0flip")!)
    let loaded = waitUntil(timeout: 5.0) { !webView.isLoading }
    try expect(loaded, "Flip fixture failed to load")
    spinRunLoop(seconds: 0.1)

    delegate.flipPage(forward: true)
    spinRunLoop(seconds: 0.35)

    var evalResult: [Any]?
    webView.evaluateJavaScript("[window.__keys.join(','), window.scrollY]") { res, _ in
        evalResult = res as? [Any]
    }
    _ = waitUntil(timeout: 2.0) { evalResult != nil }
    let keys = evalResult?.first as? String ?? ""
    let scrollY = (evalResult?.last as? NSNumber)?.doubleValue ?? -1
    try expect(keys.contains("ArrowRight"), "flipPage did not dispatch ArrowRight in horizontal reader")
    try expect(scrollY == 0, "flipPage double-jumped: dispatched ArrowRight AND scrolled window.scrollY to \(scrollY)")
}

// -------------------------------------------------------------------------
// P0-4: Secondary windows keep NSApp in .accessory policy (no Dock icon flash)
// -------------------------------------------------------------------------
runner.run("p0_4_no_dock_flash") {
    let delegate = P0AppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupWebView()
    delegate.setupDrawerControls()

    try expect(NSApp.activationPolicy() == .accessory, "App should start in .accessory policy")

    delegate.openStatsDashboard()
    spinRunLoop(seconds: 0.1)
    try expect(NSApp.activationPolicy() == .accessory, "openStatsDashboard() switched activationPolicy away from .accessory (causes Dock flash)")
    for w in NSApp.windows where w.title == "阅读统计看板" {
        w.close()
    }
    spinRunLoop(seconds: 0.05)
    try expect(NSApp.activationPolicy() == .accessory, "Closing stats window altered activationPolicy")

    delegate.openReadingFontPicker()
    spinRunLoop(seconds: 0.1)
    try expect(NSApp.activationPolicy() == .accessory, "openReadingFontPicker() switched activationPolicy away from .accessory (causes Dock flash)")
    for w in NSApp.windows where w.title == "正文字体" {
        w.close()
    }
    spinRunLoop(seconds: 0.05)
    try expect(NSApp.activationPolicy() == .accessory, "Closing font picker altered activationPolicy")
}

runner.finishAndExit()
'''


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Phase P0 automated acceptance tests.")
    parser.add_argument("--only", default="", help="Comma-separated case IDs (e.g. p0_1_menu_autohide_and_sync)")
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    args = parser.parse_args()

    extra: list[str] = []
    if args.only:
        # Allow short aliases like p0_1 -> p0_1_menu_autohide_and_sync
        alias_map = {
            "p0_1": "p0_1_menu_autohide_and_sync",
            "p0_2": "p0_2_theme_toggle_sync",
            "p0_3": "p0_3_scroll_and_flippage",
            "p0_4": "p0_4_no_dock_flash",
        }
        resolved = [alias_map.get(tok.strip().lower(), tok.strip()) for tok in args.only.split(",") if tok.strip()]
        extra = ["--only", ",".join(resolved)]

    result = test_harness.compile_and_run_swift_suite("p0", SWIFT_TEST, extra_args=extra)
    return test_harness.print_suite_report(result, as_json=args.json)


if __name__ == "__main__":
    raise SystemExit(main())
