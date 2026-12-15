import Foundation

/// 每日统计使用的日期键（本地时区，`yyyy-MM-dd`）。
func readingDayKey(for date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// `< 60` 分钟显示「N 分钟」；整点显示「N 小时」；其余显示「N 小时 M 分钟」。
func formatReadingDuration(minutes: Int) -> String {
    let minutes = max(0, minutes)
    guard minutes >= 60 else { return "\(minutes) 分钟" }
    let hours = minutes / 60
    let rest = minutes % 60
    return rest == 0 ? "\(hours) 小时" : "\(hours) 小时 \(rest) 分钟"
}

/// 连续阅读天数：当日阅读 ≥ 60 秒计 1 天。
/// 今天尚未达标但昨天有阅读时，连续记录仍然保持（从昨天往前计），今天读完即可续上。
func calculateReadingStreak(dailySeconds: [String: Double], referenceDate: Date, calendar: Calendar = .current) -> Int {
    let threshold: Double = 60
    func qualifies(_ date: Date) -> Bool { (dailySeconds[readingDayKey(for: date, calendar: calendar)] ?? 0) >= threshold }
    var day = calendar.startOfDay(for: referenceDate)
    if !qualifies(day) {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
        day = yesterday
    }
    var streak = 0
    while qualifies(day) {
        streak += 1
        guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
        day = previous
    }
    return streak
}

/// 历史最长连续阅读天数（当日 ≥ 60 秒计 1 天）。
func calculateLongestStreak(dailySeconds: [String: Double], calendar: Calendar = .current) -> Int {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let days = dailySeconds.filter { $0.value >= 60 }.keys
        .compactMap { formatter.date(from: $0) }
        .map { calendar.startOfDay(for: $0) }
        .sorted()
    var longest = 0
    var current = 0
    var previous: Date?
    for day in days {
        if let previous, let next = calendar.date(byAdding: .day, value: 1, to: previous), calendar.isDate(next, inSameDayAs: day) {
            current += 1
        } else if previous.map({ calendar.isDate($0, inSameDayAs: day) }) != true {
            current = 1
        }
        longest = max(longest, current)
        previous = day
    }
    return longest
}

struct StatsDayItem: Identifiable {
    var id: String { dateKey }
    let dateKey: String
    let label: String
    let minutes: Int
    let opens: Int
    let isToday: Bool
    var weekdayLabel: String = ""
    var seconds: Double?
}

enum StatsRange: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 30

    var id: Int { rawValue }
    var title: String { self == .week ? "近 7 天" : "近 30 天" }
}

struct ReadingStatsSnapshot {
    let todayMinutes: Int
    let todayOpens: Int
    let totalMinutes: Int
    let totalOpens: Int
    let streakDays: Int
    /// 最近 30 天（含今天），按时间升序。
    let recentDays: [StatsDayItem]
    var goalMinutes: Int = 30
    var longestStreak: Int = 0

    func days(in range: StatsRange) -> [StatsDayItem] {
        Array(recentDays.suffix(range.rawValue))
    }

    func averageMinutes(in range: StatsRange) -> Int {
        let days = days(in: range)
        guard !days.isEmpty else { return 0 }
        return Int((Double(totalMinutes(in: range)) / Double(days.count)).rounded())
    }

    func totalMinutes(in range: StatsRange) -> Int {
        Int(days(in: range).reduce(0.0) { $0 + ($1.seconds ?? Double($1.minutes * 60)) } / 60)
    }

    func achievedDays(in range: StatsRange) -> Int {
        days(in: range).filter { $0.minutes >= goalMinutes }.count
    }

    /// 今日目标完成比例（0…1+）。
    var todayProgress: Double { goalMinutes > 0 ? Double(todayMinutes) / Double(goalMinutes) : 0 }
    var goalPercent: Int { goalMinutes > 0 ? min(todayMinutes, goalMinutes) * 100 / goalMinutes : 0 }

    var weeklyAverageMinutes: Int { averageMinutes(in: .week) }
}
