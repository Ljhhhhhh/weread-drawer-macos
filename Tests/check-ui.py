#!/usr/bin/env python3
"""Acceptance tests for reading controls, preferences, statistics and status menu."""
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
    var exact = ReadingStatsSnapshot(todayMinutes: 29, todayOpens: 1, totalMinutes: 29, totalOpens: 1, streakDays: 1, recentDays: [], goalMinutes: 100)
    try expect(exact.goalPercent == 29, "avoid dropping a percentage point due to floating-point truncation")
    exact.goalMinutes = 20
    try expect(exact.goalPercent == 100, "the goal ring must stop at 100%")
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
    let center = NSPoint(x: summary.frame.midX, y: summary.frame.midY)
    try expect(summary.hitTest(center) === summary, "the hosted overview must not intercept the menu button")
    let prefs = menu.items.first { $0.action == #selector(AppDelegate.openPreferences) }
    try expect(prefs?.keyEquivalent == ",", "Preferences item should show ⌘,")
    let submenus = menu.items.filter { $0.submenu != nil && !$0.isHidden }
    try expect(submenus.map(\.title) == ["阅读外观", "窗口布局"], "Group appearance and layout, hide empty history")
    try expect(menu.items.first?.title == "继续阅读", "hidden drawer should offer continue reading")
    let heights = menu.item(withTitle: "窗口布局")?.submenu?.item(withTitle: "抽屉高度")?.submenu?.items ?? []
    try expect(heights.filter { $0.state == .on }.map(\.tag) == [85], "Height submenu should check the current preset")
    let themes = submenus.first { $0.title == "阅读外观" }?.submenu?.items ?? []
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
    let selected = evaluate(webView, "getComputedStyle(document.querySelector('#c2 .readerCatalog_list_item_inner')).boxShadow") as? String ?? ""
    try expect(read == unread && read == "rgba(0, 0, 0, 0)", "No chapter should be marked read based on order")
    try expect(selected.contains("inset"), "Current chapter should show a distinct marker")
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


runner.run("ui_9_chapter_reflow_and_turns") {
    let delegate = makeDelegate()
    let web = delegate.webView!
    let html = """
        <!doctype html><body class="wr_page_reader wr_whiteTheme">
        <div class="readerCatalog_list_item readerCatalog_list_item_selected"><span class="readerCatalog_list_item_title_text">序言</span></div>
        <div class="readerCatalog_list_item"><span class="readerCatalog_list_item_title_text">第一章</span></div>
        <div class="wr_horizontalReader">
            <div id="preRenderContent" style="width:200px;position:relative;overflow:hidden">
              <h2>第一章</h2><p style="width:600px;height:120px">
                  <span data-wr-role="text" style="position:absolute;left:0;top:40px;width:60px;height:20px">开始</span>
                  <span data-wr-role="text" style="position:absolute;left:200px;top:40px;width:125px;height:20px">中间</span>
                  <span data-wr-role="text" style="position:absolute;left:400px;top:40px;width:188px;height:20px">末页</span>
              </p>
            </div>
            <div class="renderTargetContainer"><div class="wr_canvasContainer"><canvas width="200" height="150"></canvas></div></div>
            <div class="renderTarget_pager"><div class="renderTarget_pager_content_single">
              <button class="renderTarget_pager_button">上一页</button>
              <button class="renderTarget_pager_button renderTarget_pager_button_right">下一页</button>
            </div></div>
        </div>
        <script>
          window.onresize = () => {};
          const paint = width => {
              const ctx = document.querySelector('canvas').getContext('2d');
              ctx.clearRect(0, 0, 200, 150);
              ctx.fillRect(0, 42, width, 16);
          };
          function enter() {
              document.querySelector('.readerCatalog_list_item_selected').classList.remove('readerCatalog_list_item_selected');
              document.querySelectorAll('.readerCatalog_list_item')[1].classList.add('readerCatalog_list_item_selected');
              paint(60);
          }
        </script></body>
        """
    web.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/abc")!)
    try expect(waitUntil { delegate.hasReadableContent }, "canvas reader did not load")
    try expect(delegate.topBar?.chapterDetail == "", "preloading a different chapter must not change progress")
    _ = evaluate(web, "document.querySelector('.renderTarget_pager_button_right').click(); enter()")
    try expect(waitUntil { delegate.topBar?.chapterDetail.contains("本章 1 / 3") == true }, "next chapter should start at the first page")
    _ = evaluate(web, "document.querySelector('.renderTarget_pager_button_right').click(); paint(125)")
    try expect(waitUntil { delegate.topBar?.chapterDetail.contains("本章 2 / 3") == true }, "confirmed turn should update the footer")
    _ = evaluate(web, "document.querySelector('.renderTarget_pager_button_right').click()")
    spinRunLoop(seconds: 0.45)
    try expect(delegate.topBar?.chapterDetail.contains("本章 2 / 3") == true, "a click without a redraw must not advance")
    _ = evaluate(web, "document.querySelector('.renderTarget_pager_button').click(); paint(60)")
    try expect(waitUntil { delegate.topBar?.chapterDetail.contains("本章 1 / 3") == true }, "previous page should move back once")
    let custom = ReadingLayout(["size": 22, "leading": 18, "margin": 40])
    delegate.setReadingLayout(custom)
    try expect(waitUntil { !delegate.readingFont.isApplying }, "layout request should complete")
    let saved = UIAppDelegate(); saved.loadSavedSettings()
    try expect(saved.readingFont.layout == custom, "layout must persist")
    let css = "getComputedStyle(document.querySelector('p')).fontSize + '/' + getComputedStyle(document.documentElement).getPropertyValue('--drawer-custom-margin').trim()"
    try expect(evaluate(web, css) as? String == "22px/40px", "adjust the real measurement DOM")
    _ = evaluate(web, "const layout = document.querySelector('#preRenderContent'); layout.innerHTML = layout.innerHTML.replace('600px', '800px')")
    try expect(waitUntil { delegate.topBar?.chapterDetail.contains("1 / 4") == true }, "reflow should identify the visible page in the new layout")
    _ = evaluate(web, "paint(188); document.querySelector('.renderTarget_pager_button_right').click()")
    try expect(waitUntil { delegate.topBar?.chapterDetail.contains("3 / 4") == true }, "jump should reflect the actual page rather than a single click")
    _ = evaluate(web, "layout.innerHTML = layout.innerHTML.replace('width:125px', 'width:188px')")
    try expect(waitUntil { delegate.topBar?.chapterDetail == "本章共 4 页" }, "indistinguishable pages must not display an invented number")
    delegate.setReadingLayout(ReadingLayout())
    try expect(waitUntil { !delegate.readingFont.isApplying }, "reset should finish")
    try expect(evaluate(web, css) as? String == "16px/", "default should return control to the book")
}

runner.run("ui_10_reading_time_and_recent_books") {
    let delegate = makeDelegate()
    let web = delegate.webView!
    delegate.openCount = 0; delegate.dailyOpenCounts = [:]; delegate.dailySeconds = [:]; delegate.totalSeconds = 0
    delegate.recentBooks.clear()
    delegate.showDrawer()
    settleAnimation(delegate)
    let html = "<title>长河 - 微信读书</title><div class='readerChapterContent'><p>正文</p></div>"
    web.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/shelf")!)
    spinRunLoop(seconds: 0.25)
    try expect(delegate.currentSessionStartTime == nil && delegate.recentBooks.books.isEmpty, "shelf must remain excluded")
    let url = URL(string: "https://weread.qq.com/web/reader/abck123?offset=500&st=private")!
    web.loadHTMLString(html, baseURL: url)
    try expect(waitUntil { delegate.currentSessionStartTime != nil }, "visible reading content should start the timer")
    delegate.recordSessionTime(now: delegate.currentSessionStartTime!.addingTimeInterval(4.9))
    try expect(delegate.openCount == 0 && delegate.totalSeconds == 0, "brief opens must not affect duration or opens")
    let midnight = Calendar.current.startOfDay(for: Date())
    delegate.noteReadingActivity(now: midnight.addingTimeInterval(-45))
    delegate.recordSessionTime(now: midnight.addingTimeInterval(44))
    try expect(delegate.dailySeconds[dayKey(1)] == 45 && delegate.dailySeconds[dayKey(0)] == 44, "split at local midnight")
    try expect(delegate.makeStatsSnapshot().totalMinutes(in: .week) == 1, "aggregate seconds before rounding")
    delegate.noteReadingActivity(now: midnight)
    delegate.recordSessionTime(now: midnight.addingTimeInterval(7200))
    try expect(delegate.openCount == 1 && delegate.totalSeconds == 89 + AppDelegate.readingIdleTimeout, "one opening, activity capped at idle threshold")
    delegate.noteReadingActivity()
    _ = evaluate(web, "document.body.insertAdjacentHTML('beforeend','<div class=readerNotePanel>笔记</div>')")
    try expect(waitUntil { delegate.currentSessionStartTime == nil }, "notes must pause the timer")
    _ = evaluate(web, "document.querySelector('.readerNotePanel').remove()")
    try expect(waitUntil { delegate.currentSessionStartTime != nil }, "closing notes resumes reading")
    delegate.openPreferences()
    try expect(delegate.currentSessionStartTime == nil, "preferences must pause reading")
    delegate.preferencesWindowController?.window?.close()
    try expect(waitUntil { delegate.currentSessionStartTime != nil }, "closing preferences resumes reading")
    try expect(delegate.recentBooks.books.first?.url?.absoluteString == "https://weread.qq.com/web/reader/abc", "recent entries must omit all chapter and search data")
    for index in 1...6 {
        delegate.recentBooks.record(url: URL(string:"https://weread.qq.com/web/reader/abc\(index)")!, title: "书\(index)")
    }
    delegate.recentBooks.record(url: url, title: "长河")
    delegate.recentBooks.record(url: url, title: "长河")
    delegate.recentBooks.record(url: URL(string:"https://example.com/web/reader/evil")!, title: "跳转")
    try expect(RecentBooks().books.map(\.id) == ["abc", "abc6", "abc5", "abc4", "abc3"], "five deduplicated local books in recency order")
    try expect(delegate.recentMenu().items.first?.state == .on, "highlight current book")
    delegate.clearRecentBooks()
    delegate.rememberCurrentBook()
    try expect(RecentBooks().books.isEmpty, "an observer update must not undo clearing")
    delegate.hideDrawer()
    settleAnimation(delegate)
}

runner.run("ui_11_catalog_scroll_and_handle") {
    let delegate = makeDelegate()
    let web = delegate.webView!
    let html = """
        <body style="margin:0"><div style="height:3000px"></div>
        <div class="readerCatalog" style="display:none;position:fixed">
        <div class="readerCatalog_list_scroll_area" style="overflow-y:auto;max-height:320px"><ul class="readerCatalog_list"></ul></div></div>
        <script>
        for(let i=0;i<100;i++) {
            const item=document.createElement('li');
            item.className='readerCatalog_list_item'+(i===74?' readerCatalog_list_item_selected':'');
            item.innerHTML='<div class="readerCatalog_list_item_inner"><span class="readerCatalog_list_item_title_text">第'+i+'章</span></div>';
            document.querySelector('ul').append(item);
        }
        </script></body>
        """
    web.loadHTMLString(html, baseURL: URL(string: "https://weread.qq.com/web/reader/abc")!)
    try expect(waitUntil { !web.isLoading && delegate.catalogButton?.isHidden == false }, "catalog fixture did not load")
    _ = evaluate(web, "window.scrollTo(0, 300)")
    delegate.toggleCatalog()
    let placed = """
        (() => {
            const item = document.querySelector('.readerCatalog_list_item_selected'), list = document.querySelector('.readerCatalog_list_scroll_area');
            const ratio = (item.getBoundingClientRect().top - list.getBoundingClientRect().top) / (list.clientHeight - item.offsetHeight);
            return list.scrollTop > 0 && Math.abs(ratio - .32) < .02 && window.scrollY === 300;
        })()
        """
    try expect(waitUntil { evaluate(web, placed) as? Bool == true }, "opening must bring chapter 75 into the upper third without scrolling the book")
    delegate.closeCatalog()
    try expect(!HandleView.allowsHover(now: 4, suppressedUntil: 5, buttons: 0, travel: 0), "ignore post-hide hover")
    try expect(!HandleView.allowsHover(now: 6, suppressedUntil: 5, buttons: 1, travel: 0), "ignore dragging")
    try expect(!HandleView.allowsHover(now: 6, suppressedUntil: 5, buttons: 0, travel: 12), "ignore passing over")
    try expect(HandleView.allowsHover(now: 6, suppressedUntil: 5, buttons: 0, travel: 1), "allow deliberate hover")
}

runner.run("ui_12_panel_navigation_and_close") {
    let delegate = makeDelegate()
    delegate.openPreferences()
    guard let prefs = delegate.preferencesWindowController?.window else { throw __TestFailure(message: "preferences missing") }
    for pane in PreferencesPane.allCases {
        delegate.preferences.pane = pane
        spinRunLoop(seconds: 0.1)
        try expect(prefs.contentView?.bounds.size == PreferencesView.windowSize, "switching to \(pane) resized preferences")
    }
    prefs.performClose(nil)
    try expect(delegate.preferencesWindowController == nil, "closing preferences must release the controller")
    delegate.openStatsDashboard()
    guard let stats = delegate.statsWindowController?.window else { throw __TestFailure(message: "stats missing") }
    try expect(stats.contentView?.bounds.size == StatsDashboardView.windowSize, "empty stats should keep the same size")
    stats.performClose(nil)
    try expect(delegate.statsWindowController == nil, "closing statistics must release the controller")
}

runner.finishAndExit()
'''


def main() -> int:
    parser = argparse.ArgumentParser(description="Run UI acceptance tests.")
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
        "ui_9": "ui_9_chapter_reflow_and_turns",
        "ui_10": "ui_10_reading_time_and_recent_books",
        "ui_11": "ui_11_catalog_scroll_and_handle",
        "ui_12": "ui_12_panel_navigation_and_close",
    }
    requested = [tok.strip().lower() for tok in args.only.split(",") if tok.strip()]
    resolved = [alias_map.get(tok, tok) for tok in requested]
    extra = ["--only", ",".join(resolved)] if resolved else []
    result = test_harness.compile_and_run_swift_suite("ui", SWIFT_TEST, extra_args=extra)
    return test_harness.print_suite_report(result, as_json=args.json)


if __name__ == "__main__":
    raise SystemExit(main())
