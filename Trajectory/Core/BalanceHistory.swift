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
