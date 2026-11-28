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

    /// 阅读交互心跳：空闲超过 3 分钟后再次活跃，先结算旧会话再开启新会话。
    func noteReadingActivity() {
        let now = Date()
        defer { lastReadingActivityTime = now }
        guard panel?.isVisible == true else { return }
        if currentSessionStartTime == nil {
            currentSessionStartTime = now
        } else if let last = lastReadingActivityTime, now.timeIntervalSince(last) > Self.readingIdleTimeout {
            recordSessionTime(now: now)
            currentSessionStartTime = now
        }
    }

    /// 当前会话截至目前的有效时长（空闲部分不计）。
    func activeSessionSeconds(now: Date = Date()) -> TimeInterval {
        guard let start = currentSessionStartTime else { return 0 }
        var end = now
        if let last = lastReadingActivityTime {
            end = min(end, last.addingTimeInterval(Self.readingIdleTimeout))
        }
        return max(0, end.timeIntervalSince(start))
    }

    func recordSessionTime(now: Date = Date()) {
        if currentSessionStartTime != nil {
            let elapsed = activeSessionSeconds(now: now)
            let today = todayKey()
            totalSeconds += elapsed
            dailySeconds[today, default: 0] += elapsed
            UserDefaults.standard.set(totalSeconds, forKey: "WeReadTotalReadSeconds")
            UserDefaults.standard.set(dailySeconds, forKey: "WeReadDailyReadSeconds")
            currentSessionStartTime = nil
            updateStatsMenuItem()
        }
    }

    // MARK: 每日目标

    func setDailyGoalMinutes(_ minutes: Int) {
        dailyGoalMinutes = min(max(minutes, Self.dailyGoalRange.lowerBound), Self.dailyGoalRange.upperBound)
        UserDefaults.standard.set(dailyGoalMinutes, forKey: "WeReadDailyGoalMinutes")
        updateStatsMenuItem()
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
        updateStatsMenuItem()
        return true
    }

    func todayKey(for date: Date = Date()) -> String {
        readingDayKey(for: date)
    }

    /// 汇总历史、今日与当前未结算会话的统计快照。
    func makeStatsSnapshot(now: Date = Date()) -> ReadingStatsSnapshot {
        let live = activeSessionSeconds(now: now)
        var seconds = dailySeconds
        seconds[todayKey(for: now), default: 0] += live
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
                opens: dailyOpenCounts[key] ?? 0,
                isToday: offset == 0,
                weekdayLabel: offset == 0 ? "今" : weekday
            )
        }
        let today = todayKey(for: now)
        return ReadingStatsSnapshot(
            todayMinutes: Int((seconds[today] ?? 0) / 60),
            todayOpens: dailyOpenCounts[today] ?? 0,
            totalMinutes: Int((totalSeconds + live) / 60),
            totalOpens: openCount,
            streakDays: calculateReadingStreak(dailySeconds: seconds, referenceDate: now),
            recentDays: recent,
            goalMinutes: dailyGoalMinutes,
            longestStreak: calculateLongestStreak(dailySeconds: seconds)
        )
    }

    func updateStatsMenuItem() {
        let stats = makeStatsSnapshot()
        let today = formatReadingDuration(minutes: stats.todayMinutes)
        let total = formatReadingDuration(minutes: stats.totalMinutes)
        statsMenuItem?.title = "今日 \(today) · 累计 \(total)"
        statsSummaryView?.update(stats: stats)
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
        window.delegate = self
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
