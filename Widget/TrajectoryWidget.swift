import HealthKit
import SwiftUI
import WidgetKit

struct DayEntry: TimelineEntry {
    var date: Date
    /// Nil until the app has been opened once.
    var now: DaySnapshot.Now?
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: Date(), now: .init(caloriesLeft: 1200, steps: 6000, stepGoal: 10_000))
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)) } else { load(completion) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        load { entry in
            // iOS decides how often this really runs. Midnight is included so the day rolls over.
            let soon = entry.date.addingTimeInterval(15 * 60)
            let midnight = Calendar.current.nextDate(after: entry.date, matching: DateComponents(hour: 0), matchingPolicy: .nextTime) ?? soon
            completion(Timeline(entries: [entry], policy: .after(min(soon, midnight))))
        }
    }

    private func load(_ done: @escaping (DayEntry) -> Void) {
        let date = Date()
        let saved = DaySnapshot.load()
        let finish = { (steps: Int?) in done(DayEntry(date: date, now: saved?.now(liveSteps: steps, at: date))) }
        guard HKHealthStore.isHealthDataAvailable() else { return finish(nil) }
        let predicate = HKQuery.predicateForSamples(withStart: Calendar.current.startOfDay(for: date), end: date, options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: predicate,
                                      options: .cumulativeSum) { _, result, _ in
            finish(result?.sumQuantity().map { Int($0.doubleValue(for: .count())) })
        }
        HKHealthStore().execute(query)
    }
}

struct DayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DayEntry

    var body: some View {
        if let now = entry.now {
            if family == .systemMedium {
                HStack(spacing: 16) {
                    calories(now).frame(maxWidth: .infinity, alignment: .leading)
                    steps(now).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) { calories(now); steps(now) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Open Trajectory once to fill this in.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func calories(_ now: DaySnapshot.Now) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(abs(now.caloriesLeft).formatted()).font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(now.caloriesLeft < 0 ? "cal over" : "cal left").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func steps(_ now: DaySnapshot.Now) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(now.stepsToGo > 0 ? "\(now.stepsToGo.formatted()) steps to go" : "Step goal hit")
                .font(.subheadline.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
            ProgressView(value: Double(min(now.steps, now.stepGoal)), total: Double(max(now.stepGoal, 1))).tint(.green)
            Text("\(now.steps.formatted()) of \(now.stepGoal.formatted())").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

@main
struct TrajectoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: DayProvider()) { entry in
            DayWidgetView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Calories left and steps to go.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
