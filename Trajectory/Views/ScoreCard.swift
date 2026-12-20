import Charts
import SwiftUI

/// The daily score and the "1% better" curve it builds.
struct ScoreCard: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    var now: Date

    private struct Day: Identifiable {
        var date: Date
        var score: DayScore
        var growth = 1.0
        var id: Date { date }
    }

    /// From the first thing logged in the app, up to 60 days back. Imported weights don't start it.
    private var dates: [Date] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let logged = store.data.foods.map(\.date) + store.data.sleep.map(\.awake) + store.data.workouts.map(\.date)
        guard let first = logged.min().map({ calendar.startOfDay(for: $0) }) else { return [] }
        let back = min(max(calendar.dateComponents([.day], from: first, to: today).day ?? 0, 0), 59)
        return (0...back).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
    }

    private func trained(_ day: Date) -> Bool {
        !store.workouts(on: day).isEmpty || !health.activity(on: day).workouts.isEmpty
    }

    private func score(_ day: Date) -> DayScore {
        let calendar = Calendar.current
        let summary = DaySummary(day: day, now: now, store: store, health: health)
        let week = (1...6).compactMap { calendar.date(byAdding: .day, value: -$0, to: day) }.filter(trained).count
        return DayScore.make(sleepHours: store.sleep(on: day)?.hours, sleepTarget: store.data.profile.sleepTarget,
                             eaten: summary.eaten, budget: summary.fullDay.total, protein: summary.protein,
                             proteinTarget: store.data.profile.proteinTarget, steps: summary.activity.steps,
                             stepGoal: summary.plan?.steps ?? store.data.profile.referenceSteps,
                             trained: trained(day), trainedDaysInPastWeek: week)
    }

    var body: some View {
        let dates = dates
        var days = dates.map { Day(date: $0, score: score($0)) }
        // Today isn't finished, so it joins the curve tomorrow.
        let growth = DayScore.growth(days.dropLast().map(\.score.total))
        for i in growth.indices { days[i].growth = growth[i] }
        let today = days.last?.score
        return Card {
            if let today {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("1% score today").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(today.total)").font(.system(size: 44, weight: .bold, design: .rounded)) + Text(" / 100").font(.title3).foregroundColor(.secondary)
                    }
                    Spacer()
                    if let last = growth.last {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(last.formatted(.number.precision(.fractionLength(2))))×")
                                .font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(Color.accentColor)
                            Text("since you started").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(spacing: 8) {
                    part("Sleep", today.sleep)
                    part("Food", today.food)
                    part("Steps", today.steps)
                    part("Training", today.training)
                }
                if growth.count >= 2 {
                    Chart(days.dropLast()) { day in
                        AreaMark(x: .value("Day", day.date, unit: .day), yStart: .value("Base", 1), yEnd: .value("Growth", day.growth))
                            .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Day", day.date, unit: .day), y: .value("Growth", day.growth))
                            .foregroundStyle(Color.accentColor).lineStyle(.init(lineWidth: 2.5))
                    }
                    .chartYScale(domain: .automatic(includesZero: false)).frame(height: 110)
                    Text("A perfect day grows the curve 1%. Rest days count once you've trained three times in a week.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("1% score").font(.headline)
                Text("Log food, sleep or a workout to start your curve.").foregroundStyle(.secondary)
            }
        }
        .task(id: dates.count) {
            // Steps and workouts for earlier days, including the week before the first one.
            guard let first = dates.first else { return }
            for offset in -6..<dates.count {
                if let day = Calendar.current.date(byAdding: .day, value: offset, to: first) { await health.refresh(day) }
            }
        }
    }

    private func part(_ title: String, _ points: Int) -> some View {
        HStack {
            Text(title).font(.subheadline).frame(width: 70, alignment: .leading)
            ProgressView(value: Double(points), total: 25).tint(.accentColor)
            Text("\(points)").font(.subheadline).monospacedDigit().foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
        }
    }
}
