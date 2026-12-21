import Foundation

/// A day's calories above (positive) or below (negative) maintenance, written down before food was logged in the app.
struct DailyBalance: Codable, Identifiable, Equatable {
    var id = UUID()
    var day: Date
    var net: Int
}

enum BalanceHistory {
    /// Reads lines such as "2025-03-04 -450" or "2025-03-04 +300". Other lines are returned as skipped.
    static func parse(_ text: String, calendar: Calendar = .current) -> (entries: [DailyBalance], skipped: [String]) {
        var entries: [DailyBalance] = [], skipped: [String] = []
        let pattern = try! NSRegularExpression(pattern: #"^(\d{4})-(\d{1,2})-(\d{1,2})[\s,;]+([+-]?\d{1,5})$"#)
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let m = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else {
                skipped.append(line); continue
            }
            let part = { (i: Int) in Range(m.range(at: i), in: line).map { String(line[$0]) } ?? "" }
            guard let y = Int(part(1)), let mo = Int(part(2)), let d = Int(part(3)),
                  let net = Int(part(4).replacingOccurrences(of: "+", with: "")),
                  let date = calendar.date(from: DateComponents(year: y, month: mo, day: d)),
                  calendar.component(.day, from: date) == d else { skipped.append(line); continue }
            entries.append(DailyBalance(day: calendar.startOfDay(for: date), net: net))
        }
        return (entries, skipped)
    }

    /// One balance per day; the first list wins.
    static func merge(_ preferred: [DailyBalance], _ others: [DailyBalance], calendar: Calendar = .current) -> [DailyBalance] {
        var seen = Set<Date>()
        return (preferred + others).filter { seen.insert(calendar.startOfDay(for: $0.day)).inserted }.sorted { $0.day < $1.day }
    }

    /// Each day's balance: worked out from logged food where there is some, otherwise the written-down number.
    static func days(logged: [Date: Int], imported: [DailyBalance], calendar: Calendar = .current) -> [(day: Date, net: Int)] {
        var result: [Date: Int] = [:]
        for entry in imported { result[calendar.startOfDay(for: entry.day)] = entry.net }
        for (day, net) in logged { result[calendar.startOfDay(for: day)] = net }
        return result.map { ($0.key, $0.value) }.sorted { $0.day < $1.day }
    }

    /// Average daily balance and the pounds a week it works out to (3,500 calories a pound).
    static func summary(_ nets: [Int]) -> (average: Int, poundsPerWeek: Double)? {
        guard !nets.isEmpty else { return nil }
        let average = nets.reduce(0, +) / nets.count
        return (average, Double(average) * 7 / 3500)
    }
}

/// Whether the calorie balance and the scale tell the same story over the same stretch.
struct BalanceCheck: Equatable {
    var start: Date
    var end: Date
    /// Days in the stretch that have a calorie balance, and all days in it.
    var balanceDays: Int
    var spanDays: Int
    var weighIns: Int
    /// Pounds, negative for a loss.
    var predicted: Double
    var actual: Double
    /// Scale minus prediction. Negative means the scale is lower than the calories say.
    var gap: Double { actual - predicted }
    var linesUp: Bool { abs(gap) <= 1 || abs(gap) <= abs(predicted) * 0.25 }
    /// Enough weigh-ins over enough days to read anything into the gap.
    var confident: Bool { weighIns >= 4 && spanDays >= 14 }
    /// Calories a day the real maintenance seems to differ from the set one. Positive means higher.
    var maintenanceOffset: Int { balanceDays > 0 ? Int((-gap * 3500 / Double(balanceDays)).rounded()) : 0 }
}

extension BalanceHistory {
    /// Compares from the first to the last weigh-in inside the stretch the balances cover, counting the
    /// morning after the last balance, since that weigh-in reflects it.
    /// The scale side is a straight-line fit through every weigh-in, so one odd reading moves it less.
    /// Days without a balance are skipped rather than counted as zero. Nil with fewer than two weigh-ins.
    static func check(days: [(day: Date, net: Int)], weights: [WeightEntry], calendar: Calendar = .current) -> BalanceCheck? {
        guard let firstDay = days.map(\.day).min(), let lastDay = days.map(\.day).max(),
              let after = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: lastDay)) else { return nil }
        let inside = WeightTrend.merge(weights, []).filter { $0.date >= calendar.startOfDay(for: firstDay) && $0.date < after }
        guard inside.count >= 2, let first = inside.first, let last = inside.last else { return nil }
        let from = calendar.startOfDay(for: first.date), to = calendar.startOfDay(for: last.date)
        let span = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        guard span >= 1 else { return nil }
        let counted = days.filter { $0.day >= from && $0.day < to }
        let xs = inside.map { $0.date.timeIntervalSince(first.date) / 86_400 }, ys = inside.map(\.pounds)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let top = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let bottom = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        let slope = bottom > 0 ? top / bottom : 0
        return BalanceCheck(start: from, end: to, balanceDays: counted.count, spanDays: span, weighIns: inside.count,
                            predicted: Double(counted.reduce(0) { $0 + $1.net }) / 3500,
                            actual: slope * (xs.last ?? 0))
    }
}

/// What maintenance looks like from the scale, next to the number that is set.
struct MaintenanceEstimate: Equatable {
    var current: Int
    var suggested: Int
    /// Days with food logged, and weigh-ins, that it rests on.
    var days: Int
    var weighIns: Int
    var change: Int { suggested - current }
}

extension BalanceHistory {
    /// Real maintenance worked out from logged food and the scale: the set number moved by however far the scale
    /// says the calories are off, rounded to 10.
    /// Pass only days with food logged here. Their balances are worked out from the set maintenance, so once the
    /// suggestion is used they move with it and the gap closes. Written-down balances don't move, so including them
    /// would keep suggesting a change after it had been made.
    /// Nil until there are 14 logged days and a confident scale read, or when the change would be under 50 cal.
    static func maintenanceEstimate(logged: [(day: Date, net: Int)], weights: [WeightEntry], current: Int,
                                    calendar: Calendar = .current) -> MaintenanceEstimate? {
        guard let check = check(days: logged, weights: weights, calendar: calendar),
              check.confident, check.balanceDays >= 14 else { return nil }
        let suggested = Int((Double(current + check.maintenanceOffset) / 10).rounded()) * 10
        guard abs(suggested - current) >= 50 else { return nil }
        return MaintenanceEstimate(current: current, suggested: suggested, days: check.balanceDays, weighIns: check.weighIns)
    }
}
