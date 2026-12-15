import Charts
import SwiftUI

/// 阅读统计。连续阅读与每日目标按不同阈值计算。
struct StatsDashboardView: View {
    static let windowSize = CGSize(width: 480, height: 440)
    let stats: ReadingStatsSnapshot
    let close: () -> Void
    @State private var range: StatsRange = .week
    @State private var hoveredKey: String?

    private var days: [StatsDayItem] { stats.days(in: range) }
    private var hoveredDay: StatsDayItem? { days.first { $0.dateKey == hoveredKey } }
    private var yMax: Int { max(stats.goalMinutes + 10, Int(Double(days.map(\.minutes).max() ?? 0) * 1.15)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text("阅读统计").font(.system(size: 16, weight: .semibold))
                Text(Date.now, format: .dateTime.month().day().weekday().locale(Locale(identifier: "zh_CN")))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.brandSecondary)
                Spacer()
                ChoiceStrip(label: "统计范围", selection: $range, options: StatsRange.allCases.map { ($0, $0.title) })
                PanelCloseButton(close: close)
            }
            ReadingOverview(stats: stats, range: range)
            chartCard
            HStack {
                Text("每天读满 1 分钟计入连续阅读")
                Spacer()
                Text("累计阅读 \(formatReadingDuration(minutes: stats.totalMinutes))")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.brandSecondary)
        }
        .padding(20)
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top)
        .background(PanelSurface(tone: .reading))
        .ignoresSafeArea()
        .onChange(of: range) { hoveredKey = nil }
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
                        Text("日均 \(formatReadingDuration(minutes: stats.averageMinutes(in: range)))")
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
                    .cornerRadius(range == .week ? 4 : 2)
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
        return item.minutes > 0 ? Color.brandBlue.opacity(0.65) : Color.brandTrack
    }
}
