import Cocoa
import WebKit
import Carbon
import CoreText
import ServiceManagement
import SwiftUI
import Sparkle

extension AppDelegate {
    func settleReadingSession() {
        recordSessionTime()
    }

    /// 首次实际阅读满五秒才计入时长和次数。翻页、搜索和换章不重复计次。
    static let minimumReadSeconds: TimeInterval = 5

    var canCountReading: Bool {
        hasReadableContent && panel?.isVisible == true && !isAnimating && !isStatusMenuOpen &&
            webView?.isCatalogOpen == false && webView?.isScrollOverlayActive == false &&
            preferencesWindowController?.window?.isVisible != true &&
            statsWindowController?.window?.isVisible != true
    }

    func updateReadingEligibility() {
        if !canCountReading {
            recordSessionTime()
        } else if currentSessionStartTime == nil {
            rememberCurrentBook()
            noteReadingActivity()
        }
    }

    func noteReadingActivity(now: Date = Date()) {
        guard canCountReading else { return }
        if let last = lastReadingActivityTime, now.timeIntervalSince(last) > Self.readingIdleTimeout {
            recordSessionTime(now: now)
        }
        if currentSessionStartTime == nil { currentSessionStartTime = now }
        lastReadingActivityTime = now
    }

    func activeSessionSeconds(now: Date = Date()) -> TimeInterval {
        guard let start = currentSessionStartTime, let last = lastReadingActivityTime else { return 0 }
        let elapsed = min(now, last.addingTimeInterval(Self.readingIdleTimeout)).timeIntervalSince(start)
        return elapsed >= Self.minimumReadSeconds ? elapsed : 0
    }

    // 切过本地午夜时按天入账，快照和持久化使用同一个切分规则。
    private func addSession(from start: Date, duration: TimeInterval, to seconds: inout [String: Double]) {
        let end = start.addingTimeInterval(duration)
        var cursor = start
        while cursor < end {
            let next = min(end, Calendar.current.dateInterval(of: .day, for: cursor)?.end ?? end)
            seconds[todayKey(for: cursor), default: 0] += next.timeIntervalSince(cursor)
            cursor = next
        }
    }

    func recordSessionTime(now: Date = Date()) {
        guard let start = currentSessionStartTime else { return }
        let elapsed = activeSessionSeconds(now: now)
        currentSessionStartTime = nil
        lastReadingActivityTime = nil
        guard elapsed > 0 else { return }
        if !countedThisOpening {
            countedThisOpening = true
            openCount += 1
            dailyOpenCounts[todayKey(for: start), default: 0] += 1
            UserDefaults.standard.set(dailyOpenCounts, forKey: "WeReadDailyOpenCounts")
            UserDefaults.standard.set(openCount, forKey: "WeReadTotalOpenCount")
        }
        totalSeconds += elapsed
        addSession(from: start, duration: elapsed, to: &dailySeconds)
        UserDefaults.standard.set(totalSeconds, forKey: "WeReadTotalReadSeconds")
        UserDefaults.standard.set(dailySeconds, forKey: "WeReadDailyReadSeconds")
        updateStatsMenuSummary()
    }

    // MARK: 每日目标

    func setDailyGoalMinutes(_ minutes: Int) {
        dailyGoalMinutes = min(max(minutes, Self.dailyGoalRange.lowerBound), Self.dailyGoalRange.upperBound)
        UserDefaults.standard.set(dailyGoalMinutes, forKey: "WeReadDailyGoalMinutes")
        updateStatsMenuSummary()
        notifyPreferencesChanged()
    }

    @objc func toggleGoalToast() {
        goalToastEnabled.toggle()
        UserDefaults.standard.set(goalToastEnabled, forKey: "WeReadGoalToastEnabled")
        notifyPreferencesChanged()
    }

    func startGoalChecks() {
        goalCheckTimer?.invalidate()
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.checkReadingGoal() }
        }
        goalCheckTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        checkReadingGoal()
    }

    func stopGoalChecks() {
        goalCheckTimer?.invalidate()
        goalCheckTimer = nil
    }

    /// 今日阅读首次达到目标时，在抽屉底部弹出一次提示；同一天不再重复。
    @discardableResult
    func checkReadingGoal(now: Date = Date()) -> Bool {
        guard goalToastEnabled, panel?.isVisible == true else { return false }
        let today = todayKey(for: now)
        guard UserDefaults.standard.string(forKey: "WeReadGoalCelebratedDay") != today else { return false }
        let stats = makeStatsSnapshot(now: now)
        guard stats.todayMinutes >= dailyGoalMinutes else { return false }
        UserDefaults.standard.set(today, forKey: "WeReadGoalCelebratedDay")
        goalToastView?.show(message: "今日目标达成 · 连续 \(max(stats.streakDays, 1)) 天")
        updateStatsMenuSummary()
        return true
    }

    func todayKey(for date: Date = Date()) -> String {
        readingDayKey(for: date)
    }

    /// 汇总历史、今日与当前未结算会话的统计快照。
    func makeStatsSnapshot(now: Date = Date()) -> ReadingStatsSnapshot {
        let live = activeSessionSeconds(now: now)
        var seconds = dailySeconds
        var opens = dailyOpenCounts
        let extraOpen = live > 0 && !countedThisOpening ? 1 : 0
        if let start = currentSessionStartTime {
            addSession(from: start, duration: live, to: &seconds)
            opens[todayKey(for: start), default: 0] += extraOpen
        }
        let calendar = Calendar.current
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "M/d"
        let recent: [StatsDayItem] = (0..<StatsRange.month.rawValue).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let key = todayKey(for: date)
            let weekday = ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: date) - 1]
            return StatsDayItem(
                dateKey: key,
                label: offset == 0 ? "今天" : dayFormatter.string(from: date),
                minutes: Int((seconds[key] ?? 0) / 60),
                opens: opens[key] ?? 0,
                isToday: offset == 0,
                weekdayLabel: offset == 0 ? "今" : weekday,
                seconds: seconds[key] ?? 0
            )
        }
        let today = todayKey(for: now)
        return ReadingStatsSnapshot(
            todayMinutes: Int((seconds[today] ?? 0) / 60),
            todayOpens: opens[today] ?? 0,
            totalMinutes: Int((totalSeconds + live) / 60),
            totalOpens: openCount + extraOpen,
            streakDays: calculateReadingStreak(dailySeconds: seconds, referenceDate: now),
            recentDays: recent,
            goalMinutes: dailyGoalMinutes,
            longestStreak: calculateLongestStreak(dailySeconds: seconds)
        )
    }

    func updateStatsMenuSummary() {
        statsSummaryView?.update(stats: makeStatsSnapshot())
    }

    /// 内容自行为透明标题栏留白：不让 NSHostingView 再额外加上标题栏安全区，窗口尺寸即设计尺寸。
    static func fullBleedHost<V: View>(_ view: V) -> NSHostingView<V> {
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        return host
    }

    @objc func openStatsDashboard() {
        let contentView = StatsDashboardView(stats: makeStatsSnapshot())

        if let controller = statsWindowController, let window = controller.window {
            window.contentView = Self.fullBleedHost(contentView)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: StatsDashboardView.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "阅读统计看板"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = DesignTokens.windowBackground
        window.isReleasedWhenClosed = false
        window.contentView = Self.fullBleedHost(contentView)
        window.setContentSize(StatsDashboardView.windowSize)
        window.center()

        let controller = NSWindowController(window: window)
        statsWindowController = controller
        recordSessionTime()
        window.delegate = self
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
