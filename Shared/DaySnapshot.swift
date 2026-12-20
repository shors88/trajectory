import Foundation

/// What the home screen widget needs, handed over by the app through the shared app group.
struct DaySnapshot: Codable, Equatable {
    var day: Date
    var eaten: Int
    var maintenance: Int
    var referenceSteps: Int
    var goalAdjustment: Int
    var workoutCalories: Int
    var workoutSteps: Int
    var caloriesPerStep: Double
    var steps: Int
    var stepGoal: Int

    struct Now: Equatable {
        var caloriesLeft: Int
        var steps: Int
        var stepGoal: Int
        var stepsToGo: Int { max(stepGoal - steps, 0) }
    }

    /// `liveSteps` is Health's count, or nil when it can't be read (the phone is locked).
    func now(liveSteps: Int?, at date: Date, calendar: Calendar = .current) -> Now {
        let today = calendar.isDate(day, inSameDayAs: date)
        // On a new day nothing has been eaten or trained yet.
        let count = max(liveSteps ?? 0, today ? steps : 0)
        let walking = max(count - (today ? workoutSteps : 0), 0)
        let fromSteps = Int((Double(walking - referenceSteps) * caloriesPerStep).rounded())
        let budget = maintenance + fromSteps + goalAdjustment + (today ? workoutCalories : 0)
        return Now(caloriesLeft: budget - (today ? eaten : 0), steps: count, stepGoal: today ? stepGoal : referenceSteps)
    }

    static let group = "group.com.shors88.Trajectory"
    private static let key = "day"

    func save() {
        UserDefaults(suiteName: Self.group)?.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
    static func load() -> DaySnapshot? {
        UserDefaults(suiteName: group)?.data(forKey: key).flatMap { try? JSONDecoder().decode(DaySnapshot.self, from: $0) }
    }
}
