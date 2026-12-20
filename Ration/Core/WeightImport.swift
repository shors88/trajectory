import Foundation

/// Reads a pasted weight log, one reading per line, in whatever format it was written down.
enum WeightImport {
    struct Result: Equatable {
        var entries: [WeightEntry] = []
        /// Lines that look like data but could not be read, so nothing is dropped silently.
        var skipped: [String] = []
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func parse(_ text: String, kilograms: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> Result {
        var result = Result()
        var headerYear: Int?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            // A line such as "2024" or "2024:" sets the year for dates below it that have none.
            if let m = match(#"^\D{0,3}(20\d\d)\D{0,3}$"#, line) { headerYear = Int(m[1]); continue }
            guard line.contains(where: \.isNumber) else { continue }
            guard let (date, rest) = date(in: line, headerYear: headerYear, calendar: calendar),
                  date <= now.addingTimeInterval(86_400),
                  let pounds = weight(in: rest, kilograms: kilograms) else {
                result.skipped.append(line)
                continue
            }
            result.entries.append(WeightEntry(date: date, pounds: pounds))
        }
        return result
    }

    private static func date(in line: String, headerYear: Int?, calendar: Calendar) -> (Date, String)? {
        // 2024-12-03 or 2024/12/3
        if let m = match(#"(?<!\d)(20\d\d)[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)"#, line) {
            return make(Int(m[1]), Int(m[2]), Int(m[3]), line, m[0], calendar)
        }
        // 12/3/24 or 12-3-2024 (month first)
        if let m = match(#"(?<!\d)(\d{1,2})([-/.])(\d{1,2})\2(20\d\d|\d\d)(?![\d])"#, line) {
            return make(year(m[4]), Int(m[1]), Int(m[3]), line, m[0], calendar)
        }
        // Dec 3, 2024 / December 3rd / Dec 3 '24
        if let m = match(#"(?i)\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+'?(20\d\d)\b|,?\s+'(\d\d)\b)?"#, line) {
            let y = !m[3].isEmpty ? Int(m[3]) : !m[4].isEmpty ? year(m[4]) : headerYear
            return make(y, months.firstIndex(of: m[1].lowercased()).map { $0 + 1 }, Int(m[2]), line, m[0], calendar)
        }
        // 3 Dec 2024
        if let m = match(#"(?i)(?<!\d)(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?,?(?:\s+(20\d\d)\b)?"#, line) {
            return make(m[3].isEmpty ? headerYear : Int(m[3]), months.firstIndex(of: m[2].lowercased()).map { $0 + 1 },
                        Int(m[1]), line, m[0], calendar)
        }
        // 12/3, which needs a year heading above it
        if let m = match(#"(?<![\d.])(\d{1,2})/(\d{1,2})(?![\d/])"#, line) {
            return make(headerYear, Int(m[1]), Int(m[2]), line, m[0], calendar)
        }
        return nil
    }

    private static func year(_ text: String) -> Int? { Int(text).map { $0 < 100 ? 2000 + $0 : $0 } }

    private static func make(_ year: Int?, _ month: Int?, _ day: Int?, _ line: String, _ used: String,
                             _ calendar: Calendar) -> (Date, String)? {
        guard let year, let month, let day, (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 8)),
              calendar.component(.day, from: date) == day, let range = line.range(of: used) else { return nil }
        return (date, line.replacingCharacters(in: range, with: " "))
    }

    private static func weight(in text: String, kilograms: Bool) -> Double? {
        // Ignore clock times such as 8:30.
        let cleaned = text.replacingOccurrences(of: #"\d{1,2}:\d\d(:\d\d)?"#, with: " ", options: .regularExpression)
        guard let m = match(#"(?i)(?<![\d.])(\d{2,3}(?:\.\d+)?)(?![\d])\s*(kgs?|lbs?|pounds)?"#, cleaned),
              let value = Double(m[1]) else { return nil }
        let unit = m[2].lowercased()
        let isKg = unit.hasPrefix("kg") || (unit.isEmpty && kilograms)
        let pounds = isKg ? value / EnergyModel.kgPerPound : value
        return (70...500).contains(pounds) ? pounds : nil
    }

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}
