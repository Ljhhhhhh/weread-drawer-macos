import SwiftUI

/// 概览与统计窗口共用同一份快照。小图从左至右依次是过去七天。
struct ReadingOverview: View {
    let stats: ReadingStatsSnapshot
    let range: StatsRange
    var compact = false
    private var week: [StatsDayItem] { stats.days(in: .week) }
    private var days: [StatsDayItem] { stats.days(in: range) }

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            HStack(spacing: 9) {
                Image(systemName: "book.pages")
                    .font(.system(size: compact ? 21 : 25, weight: .medium))
                    .foregroundStyle(Color.brandAccent)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(stats.todayMinutes)").font(.rounded(compact ? 27 : 32))
                    Text("分钟").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.brandSecondary)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(stats.todayProgress >= 1 ? "今日已达标" : "今日阅读")
                        .font(.system(size: 12, weight: .semibold))
                    Text("目标 \(stats.goalMinutes) 分钟")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.brandSecondary)
                }
                GoalRing(progress: stats.todayProgress, lineWidth: 3.5)
                    .frame(width: 36, height: 36)
                    .overlay {
                        Text("\(stats.goalPercent)%")
                            .font(.rounded(10, weight: .semibold))
                    }
            }
            .padding(.horizontal, 3)
            .accessibilityElement(children: .combine)

            HStack(spacing: compact ? 8 : 10) {
                metric("连续阅读", symbol: "flame", color: .brandWarm,
                       badge: compact ? nil : "最长 \(stats.longestStreak) 天") {
                    duration(stats.streakDays, unit: "天")
                } graphic: {
                    HStack(spacing: compact ? 5 : 8) {
                        ForEach(week) { day in
                            let read = day.minutes > 0
                            if compact {
                                Capsule().fill(read ? Color.brandAccent : Color.brandTrack).frame(height: 5)
                            } else {
                                Text(day.weekdayLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(read ? Color.brandAccent : Color.brandSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 18)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(read ? Color.brandAccentWash : Color.brandField))
                                    .help("\(day.label) · \(formatReadingDuration(minutes: day.minutes))")
                            }
                        }
                    }
                    .frame(height: 18)
                }
                .help("每天读满 1 分钟计入连续阅读，最长连续 \(stats.longestStreak) 天")
                metric(range.title, symbol: "clock", color: .brandBlue,
                       badge: compact ? nil : "达标 \(stats.achievedDays(in: range)) 天") {
                    let total = stats.totalMinutes(in: range)
                    if total >= 60 { duration(total / 60, unit: "小时") }
                    if total == 0 || total % 60 != 0 { duration(total % 60, unit: "分钟") }
                } graphic: {
                    if compact {
                        miniatureChart
                    } else {
                        let count = days.filter { $0.minutes > 0 }.count
                        HStack(spacing: 8) {
                            GeometryReader { geometry in
                                Capsule().fill(Color.brandTrack)
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(Color.brandBlue)
                                            .frame(width: geometry.size.width * CGFloat(count) / CGFloat(range.rawValue))
                                    }
                            }
                            .frame(height: 5)
                            Text("读了 \(count) 天")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.brandSecondary)
                        }
                        .frame(height: 18)
                    }
                }
            }
        }
    }

    private var miniatureChart: some View {
        let peak = CGFloat(max(1, days.map(\.minutes).max() ?? 0))
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(days) { day in
                RoundedRectangle(cornerRadius: 2)
                    .fill(day.minutes == 0 ? Color.brandTrack : day.isToday ? Color.brandAccent : Color.brandBlue.opacity(0.8))
                    .frame(height: max(2, 18 * CGFloat(day.minutes) / peak))
            }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func duration(_ count: Int, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(count)").font(.rounded(compact ? 19 : 22))
            Text(unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.brandSecondary)
        }
    }

    private func metric<Value: View, Graphic: View>(_ title: String, symbol: String, color: Color, badge: String?,
                                                   @ViewBuilder value: () -> Value, @ViewBuilder graphic: () -> Graphic) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge).font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.brandField))
                }
            }
            .foregroundStyle(Color.brandSecondary)
            .font(.system(size: 11, weight: .semibold))
            HStack(alignment: .firstTextBaseline, spacing: 4) { value() }
                .lineLimit(1).minimumScaleFactor(0.75)
            graphic()
        }
        .padding(compact ? 10 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .brandCard()
        .accessibilityElement(children: .combine)
    }
}
