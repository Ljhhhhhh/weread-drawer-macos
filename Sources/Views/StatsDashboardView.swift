import Charts
import SwiftUI

/// 阅读统计。连续阅读与每日目标按不同阈值计算。
struct StatsDashboardView: View {
    static let windowSize = CGSize(width: 480, height: 440)
    let stats: ReadingStatsSnapshot
    @State private var range: StatsRange = .week
    @State private var hoveredKey: String?

    private var days: [StatsDayItem] { stats.days(in: range) }
    private var hoveredDay: StatsDayItem? { days.first { $0.dateKey == hoveredKey } }
    private var yMax: Int { max(stats.goalMinutes + 10, Int(Double(days.map(\.minutes).max() ?? 0) * 1.15)) }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M 月 d 日 EEEE"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("阅读统计").font(.system(size: 22, weight: .semibold))
                    Text(Self.dateFormatter.string(from: Date()))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.brandSecondary)
                }
                Spacer()
                ChoiceStrip(label: "统计范围", selection: $range, options: StatsRange.allCases.map { ($0, $0.title) })
            }

            HStack(alignment: .top, spacing: 12) {
                goalCard
                VStack(spacing: 12) {
                    streakCard
                    HStack(spacing: 12) {
                        smallCard(title: range.title, value: formatReadingDuration(minutes: stats.totalMinutes(in: range)))
                        smallCard(title: "累计", value: formatReadingDuration(minutes: stats.totalMinutes))
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            chartCard
        }
        .padding(EdgeInsets(top: 32, leading: 20, bottom: 18, trailing: 20))
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top)
        .background(Color.brandWindow)
        .onChange(of: range) { hoveredKey = nil }
    }

    private var goalCard: some View {
        VStack(spacing: 6) {
            ZStack {
                GoalRing(progress: stats.todayProgress, lineWidth: 10)
                VStack(spacing: 0) {
                    Text("\(stats.todayMinutes)").font(.rounded(24))
                    Text("/ \(stats.goalMinutes) 分钟")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.brandSecondary)
                }
            }
            .frame(width: 86, height: 86)
            Text(stats.todayProgress >= 1 ? "今日目标已达成" : "今日目标 \(Int((stats.todayProgress * 100).rounded()))%")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(stats.todayProgress >= 1 ? Color.brandWarm : Color.primary)
        }
        .frame(width: 132)
        .frame(maxHeight: .infinity)
        .padding(.vertical, 12)
        .brandCard()
        .accessibilityElement(children: .combine)
    }

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("连续阅读 \(Text("\(stats.streakDays) 天").foregroundColor(.brandAccent))")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("满 1 分钟计一天").font(.system(size: 10)).foregroundStyle(Color.brandSecondary)
                Spacer()
                Text("最长 \(stats.longestStreak) 天")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.brandSecondary)
            }
            WeekDots(days: stats.days(in: .week), size: 20)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
        .brandCard()
    }

    private func smallCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(Color.brandSecondary)
            Text(value)
                .font(.rounded(15))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12))
        .brandCard()
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("每日阅读").font(.system(size: 12, weight: .semibold))
                Text("目标 \(stats.goalMinutes) 分钟").font(.system(size: 11)).foregroundStyle(Color.brandWarm)
                Spacer()
                Group {
                    if let day = hoveredDay {
                        Text("\(day.label) · \(formatReadingDuration(minutes: day.minutes)) · 打开 \(day.opens) 次")
                    } else {
                        Text("日均 \(formatReadingDuration(minutes: stats.averageMinutes(in: range))) · 达标 \(stats.achievedDays(in: range)) 天")
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.brandAccent)
                .monospacedDigit()
            }
            chart.frame(maxHeight: .infinity)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 8, trailing: 14))
        .frame(maxHeight: .infinity)
        .brandCard()
    }

    private var chart: some View {
        Chart {
            ForEach(days) { item in
                BarMark(x: .value("日期", item.dateKey), y: .value("分钟", item.minutes))
                    .cornerRadius(range == .week ? 6 : 3)
                    .foregroundStyle(barColor(for: item))
            }
            RuleMark(y: .value("每日目标", stats.goalMinutes))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(Color.brandWarm.opacity(0.7))
        }
        .chartYScale(domain: 0...yMax)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { value in
                if let key = value.as(String.self), let index = days.firstIndex(where: { $0.dateKey == key }),
                   range == .week || (days.count - 1 - index) % 7 == 0 {
                    AxisValueLabel(anchor: .top) {
                        let day = days[index]
                        Text(range == .week && !day.weekdayLabel.isEmpty ? (day.isToday ? "今天" : "周" + day.weekdayLabel) : day.label)
                            .font(.system(size: 10, weight: day.isToday ? .semibold : .regular))
                            .foregroundStyle(day.isToday ? Color.primary : Color.brandSecondary)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard let plotFrame = proxy.plotFrame else { return }
                            let origin = geometry[plotFrame].origin
                            hoveredKey = proxy.value(atX: location.x - origin.x, as: String.self)
                        case .ended:
                            hoveredKey = nil
                        }
                    }
            }
        }
        .accessibilityLabel("\(range.title)每日阅读分钟数，虚线为每日目标 \(stats.goalMinutes) 分钟")
    }

    private func barColor(for item: StatsDayItem) -> Color {
        if item.isToday || item.dateKey == hoveredKey { return .brandAccent }
        return item.minutes > 0 ? Color.brandAccent.opacity(0.3) : Color.brandTrack
    }
}
