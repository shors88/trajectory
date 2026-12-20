import Foundation

/// One day's numbers, put together from saved data and Apple Health.
@MainActor
struct DaySummary {
    let day: Date
    /// Counts only the steps taken so far, so it grows as you walk.
    let budget: Budget
    /// What the budget will be if today's step plan happens. Same as `budget` for a finished day.
    let fullDay: Budget
    let foods: [FoodEntry]
    let plan: DayPlan?
    let activity: DayActivity
    let workouts: [WorkoutSession]
    let hour: Double?
    let pounds: Double
    var eaten: Int { foods.reduce(0) { $0 + $1.calories } }
    var protein: Int { foods.reduce(0) { $0 + $1.protein } }
    var remaining: Int { budget.total - eaten }

    var rations: [RationLine] {
        guard let hour else { return [] }
        return Rationer.ration(remaining: fullDay.total - eaten, eaten: foods.map(\.slot), plan: plan, hour: hour)
    }

    init(day: Date, now: Date, store: Store, health: HealthService) {
        let calendar = Calendar.current
        let c = calendar.dateComponents([.hour, .minute], from: now)
        self.day = day
        hour = calendar.isDate(day, inSameDayAs: now) ? Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 : nil
        foods = store.foods(on: day)
        plan = store.plan(on: day)
        workouts = store.workouts(on: day)
        activity = health.activity(on: day)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
        pounds = WeightTrend.smoothed(WeightTrend.merge(store.data.weights, health.weights).filter { $0.date < end })
            .last?.pounds ?? store.data.profile.fallbackPounds
        let profile = store.data.profile
        let planned = plan?.steps ?? profile.referenceSteps
        budget = EnergyModel.budget(profile: profile, pounds: pounds, activity: activity, logged: workouts,
                                    plannedSteps: planned, hour: nil)
        fullDay = EnergyModel.budget(profile: profile, pounds: pounds, activity: activity, logged: workouts,
                                     plannedSteps: planned, hour: hour)
    }

    /// The pieces the home screen widget needs to keep itself current.
    func snapshot(profile: Profile) -> DaySnapshot {
        let done = EnergyModel.workouts(logged: workouts, health: activity.workouts, pounds: pounds)
        return DaySnapshot(day: Calendar.current.startOfDay(for: day), eaten: eaten, maintenance: budget.maintenance,
                           referenceSteps: profile.referenceSteps, goalAdjustment: budget.goalAdjustment,
                           workoutCalories: budget.workoutCalories, workoutSteps: done.steps,
                           caloriesPerStep: EnergyModel.caloriesPerStep(pounds: pounds), steps: activity.steps,
                           stepGoal: plan?.steps ?? profile.referenceSteps)
    }

    /// What the chat assistant is told about today.
    func context(store: Store, health: HealthService, now: Date) -> String {
        var lines = ["Now: \(now.formatted(date: .complete, time: .shortened))",
                     "Budget from steps so far: \(budget.total) cal = \(budget.maintenance) maintenance (at \(store.data.profile.referenceSteps) steps) "
                     + "\(signed(budget.stepAdjustment)) steps \(signed(budget.workoutCalories)) workouts \(signed(budget.goalAdjustment)) goal",
                     "Eaten: \(eaten) cal, \(protein) g protein (target \(store.data.profile.proteinTarget) g). Left: \(remaining) cal",
                     "Steps so far: \(activity.steps), expected by tonight: \(fullDay.expectedSteps), which would make the budget \(fullDay.total) cal"]
        if !foods.isEmpty {
            lines.append("Food log: " + foods.map { "\($0.slot.title): \($0.name) \($0.calories) cal" }.joined(separator: "; "))
        }
        if !rations.isEmpty {
            lines.append("Suggested split of what's left: " + rations.map { "\($0.title) \($0.calories)" }.joined(separator: ", "))
        }
        if let plan {
            lines.append("Plan: \(plan.note.isEmpty ? "none written" : plan.note). Workout: \(plan.workout.isEmpty ? "none" : plan.workout)")
        }
        let done = workouts.map { w in
            w.name + ": " + (w.exercises.map { e in "\(e.name) " + e.sets.map { "\($0.pounds.formatted())x\($0.reps)" }.joined(separator: ",") }
                + (w.cardio.map { ["\($0.miles.formatted()) mile run"] } ?? [])).joined(separator: "; ")
        }
        if !done.isEmpty { lines.append("Workouts done: " + done.joined(separator: " | ")) }
        let weights = WeightTrend.merge(store.data.weights, health.weights)
        if let trend = WeightTrend.smoothed(weights).last {
            var line = "Weight trend: \(trend.pounds.formatted(.number.precision(.fractionLength(1)))) lb"
            if let change = WeightTrend.weeklyChange(weights, now: now) {
                line += ", \(change.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) lb a week lately"
            }
            lines.append(line)
        }
        let nights = Sleep.recent(store.data.sleep, days: 7, now: now)
        if let average = Sleep.averageHours(nights) {
            lines.append("Sleep: \(average.formatted(.number.precision(.fractionLength(1)))) h average over the last week (target \(store.data.profile.sleepTarget.formatted()) h)")
        }
        return lines.joined(separator: "\n")
    }

    private func signed(_ n: Int) -> String { n < 0 ? "− \(-n)" : "+ \(n)" }
}
