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

    private var earliest: Date {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        return max(since, calendar.date(byAdding: .day, value: -90, to: today) ?? today)
    }

    /// Finished days with food logged, at most 90 back. Days with nothing logged are left out, not counted as zero.
    private var dates: [Date] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        return Set(store.data.foods.map { calendar.startOfDay(for: $0.date) })
            .filter { $0 < today && $0 >= earliest }.sorted()
    }

    /// Logged days plus written-down balances for days with no food logged.
    private var days: [Day] {
        let today = Calendar.current.startOfDay(for: now)
        let logged = Dictionary(uniqueKeysWithValues: dates.map { ($0, net($0)) })
        let imported = store.data.balances.filter { $0.day < today && $0.day >= earliest }
        return BalanceHistory.days(logged: logged, imported: imported).map { Day(date: $0.day, net: $0.net) }
    }

    private func net(_ day: Date) -> Int {
        let summary = DaySummary(day: day, now: now, store: store, health: health)
        var burned = summary.budget.total - summary.budget.goalAdjustment
        // No step count at all usually means Health had no data, so don't dock a whole day of walking.
        if summary.activity.steps == 0 { burned -= summary.budget.stepAdjustment }
        return summary.eaten - burned
    }

    /// Does the scale agree with the calories? Shown under the chart.
    @ViewBuilder private func scaleCheck(_ days: [Day]) -> some View {
        let weights = WeightTrend.merge(store.data.weights, health.weights)
        let check = BalanceHistory.check(days: days.map { ($0.date, $0.net) }, weights: weights)
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))
        Text("Does the scale agree?").font(.subheadline.weight(.semibold))
        if let check {
            Text("From \(check.start.formatted(.dateTime.month().day())) to \(check.end.formatted(.dateTime.month().day())), calories predict "
                 + "\(check.predicted.formatted(style)) lb and the scale trend shows \(check.actual.formatted(style)) lb.")
                .font(.subheadline)
            if check.linesUp {
                Label("Lines up", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
            } else {
                Label("The scale is \(abs(check.gap).formatted(.number.precision(.fractionLength(1)))) lb \(check.gap < 0 ? "lower" : "higher") than the calories predict",
                      systemImage: "exclamationmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            }
            if check.confident {
                if !check.linesUp {
                    Text("Your real maintenance may be about \(abs(check.maintenanceOffset).formatted()) cal a day \(check.maintenanceOffset > 0 ? "higher" : "lower") than the \(store.data.profile.maintenance.formatted()) you set.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Rough: \(check.weighIns) weigh-ins over \(check.spanDays) day\(check.spanDays == 1 ? "" : "s"). Water swings can move the scale a few pounds, so weigh in a few times a week for a firmer read.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if check.balanceDays < check.spanDays {
                Text("\(check.spanDays - check.balanceDays) day\(check.spanDays - check.balanceDays == 1 ? " has" : "s have") no calories, so the prediction leaves \(check.spanDays - check.balanceDays == 1 ? "it" : "them") out.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Text("Need at least 2 weigh-ins in this range to compare.").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        let dates = dates
        let days = days
        let summary = BalanceHistory.summary(days.map(\.net))
        let average = summary?.average ?? 0
        Card {
            Text("Against maintenance").font(.headline)
            if days.isEmpty {
                Text("Once you've logged food for a finished day, it shows here.").foregroundStyle(.secondary)
            } else {
                Text("\(abs(average).formatted()) cal \(average <= 0 ? "below" : "above")")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("a day on average over \(days.count) day\(days.count == 1 ? "" : "s"), about "
                     + "\(abs(summary?.poundsPerWeek ?? 0).formatted(.number.precision(.fractionLength(1)))) lb a week \(average <= 0 ? "lost" : "gained")")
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
                Divider()
                scaleCheck(days)
            }
        }
        .task(id: dates.count) { for day in dates { await health.refresh(day) } }
    }
}
