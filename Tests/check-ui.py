#!/usr/bin/env python3
"""Acceptance tests for the plan C UI redesign (goal ring, streaks, toast, top bar, catalog)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_harness  # noqa: E402

SWIFT_TEST = r'''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class UIAppDelegate: AppDelegate {}

func settleAnimation(_ delegate: AppDelegate, timeout: TimeInterval = 1.5) {
    _ = waitUntil(timeout: timeout) { !delegate.isAnimating }
    spinRunLoop(seconds: 0.05)
}

func makeDelegate() -> UIAppDelegate {
    let delegate = UIAppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupHandle()
    delegate.setupWebView()
    delegate.setupDrawerControls()
    return delegate
}

func evaluate(_ webView: WKWebView, _ script: String) -> Any? {
    var result: Any?
    var done = false
    webView.evaluateJavaScript(script) { value, _ in result = value; done = true }
    _ = waitUntil(timeout: 3) { done }
    return result
}

let runner = __TestRunner()
let calendar = Calendar.current
func dayKey(_ offset: Int) -> String {
    readingDayKey(for: calendar.date(byAdding: .day, value: -offset, to: Date())!)
}

// -------------------------------------------------------------------------
runner.run("ui_1_longest_streak_and_goal_metrics") {
    try expect(calculateLongestStreak(dailySeconds: [:]) == 0, "empty history should have longest streak 0")
    let history: [String: Double] = [dayKey(9): 120, dayKey(8): 120, dayKey(7): 120, dayKey(6): 30, dayKey(5): 90, dayKey(1): 90, dayKey(0): 90]
    try expect(calculateLongestStreak(dailySeconds: history) == 3, "longest streak should be 3 (got \(calculateLongestStreak(dailySeconds: history)))")
    try expect(calculateLongestStreak(dailySeconds: ["bad-key": 999, dayKey(0): 61]) == 1, "invalid keys must be ignored")

    let days = (0..<7).map { i in StatsDayItem(dateKey: "\(i)", label: "\(i)", minutes: [0, 40, 10, 30, 0, 50, 20][i], opens: 0, isToday: i == 6) }
    let stats = ReadingStatsSnapshot(todayMinutes: 20, todayOpens: 1, totalMinutes: 500, totalOpens: 9, streakDays: 2, recentDays: days, goalMinutes: 30, longestStreak: 5)
    try expect(stats.achievedDays(in: .week) == 3, "achieved days should count minutes >= goal (got \(stats.achievedDays(in: .week)))")
    try expect(stats.totalMinutes(in: .week) == 150, "week total should be 150")
    try expect(abs(stats.todayProgress - 20.0 / 30.0) < 0.0001, "today progress should be minutes / goal")
}

// -------------------------------------------------------------------------
runner.run("ui_2_daily_goal_persistence_and_clamp") {
    UserDefaults.standard.set(1, forKey: "WeReadDailyGoalMinutes")
    let low = UIAppDelegate(); low.loadSavedSettings()
    try expect(low.dailyGoalMinutes == AppDelegate.dailyGoalRange.lowerBound, "goal below range should clamp to lower bound")
    UserDefaults.standard.set(9999, forKey: "WeReadDailyGoalMinutes")
    let high = UIAppDelegate(); high.loadSavedSettings()
    try expect(high.dailyGoalMinutes == AppDelegate.dailyGoalRange.upperBound, "goal above range should clamp to upper bound")
    UserDefaults.standard.removeObject(forKey: "WeReadDailyGoalMinutes")
    let fresh = UIAppDelegate(); fresh.loadSavedSettings()
    try expect(fresh.dailyGoalMinutes == 30, "default goal should be 30 minutes")
    try expect(fresh.goalToastEnabled, "goal toast should default to enabled")

    let delegate = makeDelegate()
    delegate.preferences.dailyGoalMinutes = 45
    try expect(UserDefaults.standard.integer(forKey: "WeReadDailyGoalMinutes") == 45, "preferences must persist WeReadDailyGoalMinutes")
    delegate.preferences.goalToast = false
    try expect(UserDefaults.standard.object(forKey: "WeReadGoalToastEnabled") as? Bool == false, "preferences must persist WeReadGoalToastEnabled")
}

// -------------------------------------------------------------------------
runner.run("ui_3_goal_toast_once_per_day") {
    UserDefaults.standard.set(5, forKey: "WeReadDailyGoalMinutes")
    UserDefaults.standard.set(true, forKey: "WeReadGoalToastEnabled")
    UserDefaults.standard.removeObject(forKey: "WeReadGoalCelebratedDay")
    UserDefaults.standard.set([dayKey(0): 600.0, dayKey(1): 120.0], forKey: "WeReadDailyReadSeconds")
    let delegate = makeDelegate()
    try expect(!delegate.checkReadingGoal(), "goal toast must not show while the drawer is hidden")
    try expect(UserDefaults.standard.string(forKey: "WeReadGoalCelebratedDay") == nil, "hidden drawer must not mark the goal as celebrated")
    // 打开抽屉后（动画完成时）立即检查一次目标，已达成则马上弹出提示。
    delegate.showDrawer()
    settleAnimation(delegate)
    try expect(delegate.goalToastView?.lastMessage == "今日目标达成 · 连续 2 天", "unexpected toast message: \(delegate.goalToastView?.lastMessage ?? "nil")")
    try expect(delegate.goalToastView?.isHidden == false, "toast view should be visible")
    try expect(!delegate.checkReadingGoal(), "goal toast must only show once per day")
    try expect(UserDefaults.standard.string(forKey: "WeReadGoalCelebratedDay") == dayKey(0), "celebrated day should be persisted")

    UserDefaults.standard.removeObject(forKey: "WeReadGoalCelebratedDay")
    delegate.preferences.goalToast = false
    try expect(!delegate.checkReadingGoal(), "goal toast must not show when disabled")
    delegate.hideDrawer()
    settleAnimation(delegate)
}

// -------------------------------------------------------------------------
runner.run("ui_4_status_menu_summary_and_details") {
    UserDefaults.standard.set(20, forKey: "WeReadDailyGoalMinutes")
    let delegate = makeDelegate()
    guard let menu = delegate.statusMenu else { throw __TestFailure(message: "status menu missing") }
    delegate.maxHeightRatio = 0.85
    delegate.themeMode = .dark
    delegate.prepareStatusMenu(menu)
    guard let summary = delegate.statsSummaryView else { throw __TestFailure(message: "reading summary missing") }
    let popover = StatusMenuPopover(menu: menu, summary: summary, onClose: {})
    try expect(summary.frame.maxY == popover.contentSize.height, "reading summary should sit at the top")
    try expect(summary.stats?.goalMinutes == 20, "summary should reflect the daily goal")
    let prefs = menu.items.first { $0.action == #selector(AppDelegate.openPreferences) }
    try expect(prefs?.keyEquivalent == ",", "Preferences item should show ⌘,")
    let submenus = menu.items.filter { $0.submenu != nil }
    try expect(submenus.count == 4, "Status menu should present the four layout and theme submenus")
    try expect(submenus.allSatisfy { $0.representedObject is String && $0.badge == nil }, "Submenu values should be plain text")
    let heights = submenus.first { $0.title == "抽屉高度" }?.submenu?.items ?? []
    try expect(heights.filter { $0.state == .on }.map(\.tag) == [85], "Height submenu should check the current preset")
    let themes = submenus.first { $0.title == "外观主题" }?.submenu?.items ?? []
    try expect(themes.filter { $0.state == .on }.map(\.action) == [#selector(AppDelegate.setThemeDark)], "Theme submenu should check the current mode")
    delegate.isStatusMenuOpen = false
}

// -------------------------------------------------------------------------
runner.run("ui_5_top_bar_titles_and_progress") {
    let info = AppDelegate.parsePageInfo(["长河", "第三章", NSNumber(value: 0.25)])
    try expect(info.book == "长河" && info.chapter == "第三章" && info.progress == 0.25, "parsePageInfo should read [book, chapter, progress]")
    try expect(AppDelegate.parsePageInfo(["书", "", NSNumber(value: -1)]).progress == nil, "negative progress means unknown")
    for pair in [[0, 10], [2, 0], [11, 10], [-1, 10]] {
        let invalid = AppDelegate.parsePageInfo(["书", "", -1, pair[0], pair[1]])
        try expect(invalid.progress == nil && invalid.pageLabel.isEmpty, "invalid page pairs must not show progress")
    }
    let bad = AppDelegate.parsePageInfo("garbage")
    try expect(bad.book.isEmpty && bad.progress == nil, "invalid page info must degrade safely")

    let delegate = makeDelegate()
    guard let bar = delegate.topBar else { throw __TestFailure(message: "top bar missing") }
    bar.setTitles(book: "长河", chapter: "第三章 · 渡口")
    try expect(bar.dragView.bookTitle == "长河" && bar.dragView.chapterTitle == "第三章 · 渡口", "two-line titles were not stored")
    bar.setPinned(true)
    try expect(bar.pinButton.isActive, "pinned state should activate the pin button")
    bar.setCatalogOpen(true)
    try expect(bar.catalogButton.isActive, "catalog open should activate the catalog button")
}

// -------------------------------------------------------------------------
runner.run("ui_6_page_info_and_catalog_checklist") {
    let delegate = makeDelegate()
    guard let webView = delegate.webView else { throw __TestFailure(message: "webView missing") }
    let html = """
    <!doctype html><html><head><title>长河 - 微信读书</title></head><body class="wr_whiteTheme">
    <div class="readerTopBar"><a class="readerTopBar_title_link">长河</a></div>
    <div class="readerCatalog"><ul class="readerCatalog_list">
      <li class="readerCatalog_list_item" id="c0"><div class="readerCatalog_list_item_inner"><div class="readerCatalog_list_item_title"><span class="readerCatalog_list_item_title_text">第一章</span></div></div></li>
      <li class="readerCatalog_list_item" id="c1"><div class="readerCatalog_list_item_inner"><div class="readerCatalog_list_item_title"><span class="readerCatalog_list_item_title_text">第二章</span></div></div></li>
      <li class="readerCatalog_list_item readerCatalog_list_item_selected" id="c2"><div class="readerCatalog_list_item_inner"><div class="readerCatalog_list_item_title"><span class="readerCatalog_list_item_title_text">第三章　渡口</span></div></div></li>
      <li class="readerCatalog_list_item" id="c3"><div class="readerCatalog_list_item_inner"><div class="readerCatalog_list_item_title"><span class="readerCatalog_list_item_title_text">第四章</span></div></div></li>
    </ul></div>
    <div class="renderTarget_pager">上一页<span id="pages">12 / 120</span>下一页</div>
    </body></html>
    """
    webView.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/uitest")!)
    _ = waitUntil(timeout: 5) { !webView.isLoading }
    spinRunLoop(seconds: 0.2)

    let info = AppDelegate.parsePageInfo(evaluate(webView, AppDelegate.pageInfoScript))
    try expect(info.book == "长河", "page-info.js book title (got \(info.book))")
    try expect(info.chapter == "第三章　渡口", "page-info.js chapter from selected catalog item (got \(info.chapter))")
    try expect(info.progress == 0.1 && info.pageLabel == "12 / 120", "use pages, not the third of four catalog items")

    delegate.syncPageInfo()
    _ = waitUntil(timeout: 2) { delegate.topBar?.dragView.bookTitle == "长河" }
    try expect(delegate.topBar?.progress == 0.1, "top bar should show page progress")
    spinRunLoop(seconds: 1.2) // Let navigation and theme sync finish before testing the observer.
    _ = evaluate(webView, "document.getElementById('pages').firstChild.data = '13 / 120'")
    try expect(waitUntil(timeout: 2) { delegate.topBar?.dragView.pageLabel == "13 / 120" && delegate.topBar?.progress == 13.0 / 120 }, "same-chapter page turn should update the header automatically")
    _ = evaluate(webView, "document.getElementById('pages').textContent = '13 / 130'")
    try expect(waitUntil(timeout: 2) { delegate.topBar?.dragView.pageLabel == "13 / 130" && delegate.topBar?.progress == 0.1 }, "reflow should update the total")
    _ = evaluate(webView, "document.getElementById('pages').remove()")
    try expect(waitUntil(timeout: 2) { delegate.topBar?.progress == nil && delegate.topBar?.dragView.pageLabel == "" }, "missing page numbers must not revert to chapter count")
    _ = evaluate(webView, "document.querySelector('#c2').insertAdjacentHTML('beforeend','<div class=readerCatalog_list_item_meta_progress>当前读到 36%</div>')")
    try expect(waitUntil(timeout: 2) { delegate.topBar?.progress == 0.36 }, "use the reader percentage for reflowable books")

    let read = evaluate(webView, "getComputedStyle(document.querySelector('#c1 .readerCatalog_list_item_title'), '::before').backgroundColor") as? String ?? ""
    let unread = evaluate(webView, "getComputedStyle(document.querySelector('#c3 .readerCatalog_list_item_title'), '::before').backgroundColor") as? String ?? ""
    try expect(read.contains("31, 138, 132"), "chapters before the current one should be checked off in teal (got \(read))")
    try expect(!unread.contains("31, 138, 132"), "chapters after the current one must stay unchecked (got \(unread))")
}

// -------------------------------------------------------------------------
runner.run("ui_7_pdf_page_progress") {
    let delegate = makeDelegate()
    guard let webView = delegate.webView, let bar = delegate.topBar else { throw __TestFailure(message: "missing web view or header") }
    let html = """
    <!doctype html><html><head><title>长河 - 微信读书</title></head><body>
    <div class="reader_pdfViewer">
      <input id="page" class="reader_pdf_tool_content_navigator_input" value="1">
      <div class="reader_pdf_tool_content_pageCount">of 42</div>
    </div></body></html>
    """
    webView.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/pdf")!)
    try expect(waitUntil { bar.dragView.pageLabel == "1 / 42" && bar.progress == 1.0 / 42 }, "PDF first page must be one-based")
    spinRunLoop(seconds: 1.2)
    _ = evaluate(webView, "document.querySelector('#page').focus(); document.querySelector('#page').value = '27'; document.dispatchEvent(new Event('scroll'))")
    spinRunLoop(seconds: 0.3)
    try expect(bar.dragView.pageLabel == "1 / 42", "editing the jump field should not change the reading position")
    _ = evaluate(webView, "document.querySelector('#page').blur(); document.querySelector('#page').value = '42'; document.dispatchEvent(new Event('scroll'))")
    try expect(waitUntil(timeout: 2) { bar.dragView.pageLabel == "42 / 42" && bar.progress == 1 }, "PDF scroll should fill the bar on the last page")
    _ = evaluate(webView, "document.querySelector('.reader_pdfViewer').__vue__ = { currentShowingPageIdx: 20, pageCount: 42 }; window.dispatchEvent(new Event('resize'))")
    try expect(waitUntil(timeout: 2) { bar.dragView.pageLabel == "21 / 42" && bar.progress == 0.5 }, "use the displayed PDF page over a pending jump target")
    webView.loadHTMLString("<html><body>书架</body></html>", baseURL: URL(string: "https://weread.qq.com/web/shelf")!)
    try expect(waitUntil { bar.dragView.pageLabel.isEmpty && bar.progress == nil && bar.dragView.bookTitle.isEmpty }, "shelf should clear PDF progress")
}

// -------------------------------------------------------------------------
runner.run("ui_8_font_picker_inline_in_preferences") {
    let delegate = makeDelegate()
    delegate.openReadingFontPicker()
    spinRunLoop(seconds: 0.3)
    try expect(NSApp.windows.contains { $0.title == "偏好设置" && $0.isVisible }, "font picking should open the Preferences window")
    try expect(!NSApp.windows.contains { $0.title == "正文字体" && $0.isVisible }, "no separate font window should open")
    try expect(delegate.preferences.pane == .appearance, "Preferences should jump to the 外观 pane")
    try expect(!delegate.readingFont.families.isEmpty, "installed font families should be loaded for the inline picker")
    delegate.preferences.applyReadingFont("")
    try expect(UserDefaults.standard.string(forKey: "WeReadReadingFontFamily") == "", "inline apply should persist the chosen font")
    for w in NSApp.windows where w.title == "偏好设置" { w.close() }
}

runner.finishAndExit()
'''


def main() -> int:
    parser = argparse.ArgumentParser(description="Run plan C UI acceptance tests.")
    parser.add_argument("--only", default="", help="Comma-separated case IDs (e.g. ui_1,ui_3)")
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    args = parser.parse_args()

    alias_map = {
        "ui_1": "ui_1_longest_streak_and_goal_metrics",
        "ui_2": "ui_2_daily_goal_persistence_and_clamp",
        "ui_3": "ui_3_goal_toast_once_per_day",
        "ui_4": "ui_4_status_menu_summary_and_details",
        "ui_5": "ui_5_top_bar_titles_and_progress",
        "ui_6": "ui_6_page_info_and_catalog_checklist",
        "ui_7": "ui_7_pdf_page_progress",
        "ui_8": "ui_8_font_picker_inline_in_preferences",
    }
    requested = [tok.strip().lower() for tok in args.only.split(",") if tok.strip()]
    resolved = [alias_map.get(tok, tok) for tok in requested]
    extra = ["--only", ",".join(resolved)] if resolved else []
    result = test_harness.compile_and_run_swift_suite("ui", SWIFT_TEST, extra_args=extra)
    return test_harness.print_suite_report(result, as_json=args.json)


if __name__ == "__main__":
    raise SystemExit(main())
