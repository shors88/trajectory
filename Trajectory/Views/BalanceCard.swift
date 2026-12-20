import Charts
import SwiftUI

/// Each finished day: calories eaten against what you burned (maintenance, plus steps and workouts).
struct BalanceCard: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    var now: Date
    var since: Date

    private struct Day: Identifiable {
        var date: Date
        /// Positive is above maintenance, negative is below.
        var net: Int
        var id: Date { date }
    }

    /// Finished days with food logged, at most 90 back. Days with nothing logged are left out, not counted as zero.
    private var dates: [Date] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let earliest = calendar.date(byAdding: .day, value: -90, to: today) ?? today
        return Set(store.data.foods.map { calendar.startOfDay(for: $0.date) })
            .filter { $0 < today && $0 >= max(since, earliest) }.sorted()
    }

    private func net(_ day: Date) -> Int {
        let summary = DaySummary(day: day, now: now, store: store, health: health)
        var burned = summary.budget.total - summary.budget.goalAdjustment
        // No step count at all usually means Health had no data, so don't dock a whole day of walking.
        if summary.activity.steps == 0 { burned -= summary.budget.stepAdjustment }
        return summary.eaten - burned
    }

    var body: some View {
        let dates = dates
        let days = dates.map { Day(date: $0, net: net($0)) }
        let average = days.isEmpty ? 0 : days.reduce(0) { $0 + $1.net } / days.count
        Card {
            Text("Against maintenance").font(.headline)
            if days.isEmpty {
                Text("Once you've logged food for a finished day, it shows here.").foregroundStyle(.secondary)
            } else {
                Text("\(abs(average).formatted()) cal \(average <= 0 ? "below" : "above")")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("a day on average over \(days.count) logged day\(days.count == 1 ? "" : "s"), about "
                     + "\((abs(Double(average)) * 7 / 3500).formatted(.number.precision(.fractionLength(1)))) lb a week \(average <= 0 ? "lost" : "gained")")
                    .font(.subheadline).foregroundStyle(.secondary)
                Chart {
                    ForEach(days) { day in
                        BarMark(x: .value("Day", day.date, unit: .day), y: .value("Calories", day.net))
                            .foregroundStyle(day.net <= 0 ? Color.accentColor : Color.orange)
                    }
                    RuleMark(y: .value("Maintenance", 0)).foregroundStyle(.secondary).lineStyle(.init(lineWidth: 1))
                }
                .chartYAxis { AxisMarks(position: .trailing) }
                .frame(height: 170)
                Text("Green is below maintenance, orange above. Maintenance here means what you burned that day from your base number, steps and workouts, before your goal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: dates.count) { for day in dates { await health.refresh(day) } }
    }
}
