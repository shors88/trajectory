import Foundation

/// What to try next time, from last time's sets ("double progression": add reps, then add weight).
enum LiftCoach {
    struct Suggestion: Equatable {
        var pounds: Double
        var reps: Int
        var addedWeight = false
    }

    static func next(after last: Exercise) -> Suggestion? {
        let sets = last.sets.filter { $0.reps > 0 }
        guard let top = sets.map(\.pounds).max() else { return nil }
        let reps = sets.filter { $0.pounds == top }.map(\.reps)
        guard let fewest = reps.min(), let most = reps.max() else { return nil }
        if top <= 0 { return Suggestion(pounds: 0, reps: most + 1) }
        if fewest >= 10 { return Suggestion(pounds: top + (top < 50 ? 2.5 : 5), reps: 8, addedWeight: true) }
        return Suggestion(pounds: top, reps: fewest + 1)
    }
}

/// A day out of 100: sleep, food, steps and training, 25 each.
struct DayScore: Equatable {
    var sleep = 0
    var food = 0
    var steps = 0
    var training = 0
    var total: Int { sleep + food + steps + training }

    static func make(sleepHours: Double?, sleepTarget: Double, eaten: Int, budget: Int, protein: Int, proteinTarget: Int,
                     steps: Int, stepGoal: Int, trained: Bool, trainedDaysInPastWeek: Int) -> DayScore {
        func share(_ value: Double, _ target: Double) -> Double { target > 0 ? min(max(value / target, 0), 1) : 1 }
        var score = DayScore()
        score.sleep = Int((25 * share(sleepHours ?? 0, sleepTarget)).rounded())
        if eaten > 0 {
            // Eating far too little scores no better than eating too much.
            let floor = Double(budget) * 0.75
            let calories = Double(eaten) < floor ? 15 * share(Double(eaten), floor)
                : max(15 - Double(max(eaten - budget - 100, 0)) / 40, 0)
            score.food = Int((calories + 10 * share(Double(protein), Double(proteinTarget))).rounded())
        }
        score.steps = Int((25 * share(Double(steps), Double(stepGoal))).rounded())
        // A rest day counts once you've already trained three times in the week.
        score.training = trained || trainedDaysInPastWeek >= 3 ? 25 : 0
        return score
    }

    /// The "1% better" curve: a perfect day multiplies by 1.01. Days never take anything away.
    static func growth(_ totals: [Int]) -> [Double] {
        var value = 1.0
        return totals.map { value *= 1 + 0.01 * Double($0) / 100; return value }
    }
}
