import Foundation

struct StrengthPoint: Identifiable, Equatable {
    var date: Date
    /// Estimated one-rep max in pounds, or best reps for a bodyweight exercise.
    var value: Double
    var id: Date { date }
}

enum Strength {
    /// Epley estimate. A single rep is its own max.
    static func oneRepMax(_ set: LiftSet) -> Double {
        guard set.reps > 0, set.pounds > 0 else { return 0 }
        return set.reps == 1 ? set.pounds : set.pounds * (1 + Double(set.reps) / 30)
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isBodyweight(_ name: String, in sessions: [WorkoutSession]) -> Bool {
        !sets(of: name, in: sessions).contains { $0.pounds > 0 }
    }

    private static func sets(of name: String, in sessions: [WorkoutSession]) -> [LiftSet] {
        sessions.flatMap(\.exercises).filter { key($0.name) == key(name) }.flatMap(\.sets)
    }

    /// Best set from each session, oldest first.
    static func history(of name: String, in sessions: [WorkoutSession]) -> [StrengthPoint] {
        let bodyweight = isBodyweight(name, in: sessions)
        return sessions.sorted { $0.date < $1.date }.compactMap { session in
            let sets = sets(of: name, in: [session])
            let best = sets.map { bodyweight ? Double($0.reps) : oneRepMax($0) }.max() ?? 0
            return best > 0 ? StrengthPoint(date: session.date, value: best) : nil
        }
    }

    /// Exercise names, most recently used first, without case duplicates.
    static func names(in sessions: [WorkoutSession]) -> [String] {
        var seen = Set<String>()
        return sessions.sorted { $0.date > $1.date }.flatMap(\.exercises).map(\.name)
            .filter { !key($0).isEmpty && seen.insert(key($0)).inserted }
    }

    static func last(_ name: String, before date: Date, in sessions: [WorkoutSession]) -> Exercise? {
        sessions.filter { $0.date < date }.sorted { $0.date > $1.date }
            .flatMap(\.exercises).first { key($0.name) == key(name) && !$0.sets.isEmpty }
    }

    /// Exercises in this session that beat every earlier session. A first attempt is not a record.
    static func records(in session: WorkoutSession, history all: [WorkoutSession]) -> [String] {
        let earlier = all.filter { $0.date < session.date && $0.id != session.id }
        return names(in: [session]).filter { name in
            guard let before = history(of: name, in: earlier).map(\.value).max() else { return false }
            let bodyweight = isBodyweight(name, in: earlier + [session])
            let now = sets(of: name, in: [session]).map { bodyweight ? Double($0.reps) : oneRepMax($0) }.max() ?? 0
            return now > before + 0.01
        }
    }
}

enum WeightTrend {
    /// Smooths out daily water swings. Gaps count for more, so an old reading doesn't drag on a new one.
    static func smoothed(_ entries: [WeightEntry], days: Double = 10) -> [WeightEntry] {
        var result: [WeightEntry] = []
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard let last = result.last else { result.append(entry); continue }
            let gap = max(entry.date.timeIntervalSince(last.date) / 86_400, 0)
            let alpha = 1 - exp(-gap / days)
            result.append(WeightEntry(id: entry.id, date: entry.date,
                                      pounds: last.pounds + alpha * (entry.pounds - last.pounds)))
        }
        return result
    }

    /// Pounds per week over the recent window, from a straight-line fit. Needs a week of data.
    static func weeklyChange(_ entries: [WeightEntry], now: Date, window: Double = 28) -> Double? {
        let recent = entries.filter { $0.date <= now && now.timeIntervalSince($0.date) <= window * 86_400 }
        guard recent.count >= 3, let first = recent.map(\.date).min(), let last = recent.map(\.date).max(),
              last.timeIntervalSince(first) >= 7 * 86_400 else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first) / 86_400 }
        let ys = recent.map(\.pounds)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let top = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let bottom = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        return bottom > 0 ? top / bottom * 7 : nil
    }

    /// One reading per day. The first list wins, so hand-entered weights beat Apple Health.
    static func merge(_ preferred: [WeightEntry], _ others: [WeightEntry], calendar: Calendar = .current) -> [WeightEntry] {
        var seen = Set<Date>()
        return (preferred.sorted { $0.date > $1.date } + others.sorted { $0.date > $1.date })
            .filter { seen.insert(calendar.startOfDay(for: $0.date)).inserted }
            .sorted { $0.date < $1.date }
    }
}

enum Sleep {
    /// Turns two clock times into a night: bedtime is the last time that clock reading came round before waking.
    static func night(asleepClock: Date, awakeClock: Date, wakeDay: Date, calendar: Calendar = .current) -> SleepEntry {
        func on(_ day: Date, _ clock: Date) -> Date {
            let c = calendar.dateComponents([.hour, .minute], from: clock)
            return calendar.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day) ?? day
        }
        let awake = on(wakeDay, awakeClock)
        var asleep = on(wakeDay, asleepClock)
        if asleep >= awake {
            asleep = on(calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay, asleepClock)
        }
        return SleepEntry(asleep: asleep, awake: awake)
    }

    static func recent(_ entries: [SleepEntry], days: Int, now: Date, calendar: Calendar = .current) -> [SleepEntry] {
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
        return entries.filter { $0.awake >= start }.sorted { $0.awake < $1.awake }
    }

    static func averageHours(_ entries: [SleepEntry]) -> Double? {
        entries.isEmpty ? nil : entries.reduce(0) { $0 + $1.hours } / Double(entries.count)
    }

    /// Minutes after noon, so bedtimes either side of midnight average and compare properly.
    static func bedtimeMinutes(_ entry: SleepEntry, calendar: Calendar = .current) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: entry.asleep)
        let minutes = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        return (minutes - 720 + 1440).truncatingRemainder(dividingBy: 1440)
    }

    static func averageBedtime(_ entries: [SleepEntry], calendar: Calendar = .current) -> Date? {
        guard !entries.isEmpty else { return nil }
        let mean = entries.reduce(0) { $0 + bedtimeMinutes($1, calendar: calendar) } / Double(entries.count)
        let clock = Int((mean + 720).rounded()) % 1440
        return calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: clock / 60, minute: clock % 60))
    }

    /// Typical minutes a bedtime strays from the average. Lower is steadier.
    static func bedtimeSpread(_ entries: [SleepEntry], calendar: Calendar = .current) -> Int? {
        guard entries.count >= 3 else { return nil }
        let values = entries.map { bedtimeMinutes($0, calendar: calendar) }
        let mean = values.reduce(0, +) / Double(values.count)
        return Int((values.reduce(0) { $0 + abs($1 - mean) } / Double(values.count)).rounded())
    }
}
