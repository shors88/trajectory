import Foundation

/// Where a day's calorie budget comes from, piece by piece.
struct Budget: Equatable {
    var maintenance: Int
    var stepAdjustment: Int
    var workoutCalories: Int
    var goalAdjustment: Int
    /// Step count the budget assumes by the end of the day.
    var expectedSteps: Int
    /// Steps left after removing those taken during workouts that are counted separately.
    var expectedWalkingSteps: Int
    var total: Int { maintenance + stepAdjustment + workoutCalories + goalAdjustment }
}

enum EnergyModel {
    static let kgPerPound = 0.45359237
    static let kmPerMile = 1.609344

    /// Net walking cost is about 0.5 kcal per kg per km (ACSM: 0.1 ml O2/kg per metre),
    /// with a step of about 0.75 m.
    static func caloriesPerStep(pounds: Double) -> Double {
        pounds * kgPerPound * 0.5 * 0.00075
    }

    /// Net running cost is about 1 kcal per kg per km (ACSM: 0.2 ml O2/kg per metre).
    static func runCalories(miles: Double, pounds: Double) -> Double {
        pounds * kgPerPound * miles * kmPerMile
    }

    static func runSteps(miles: Double) -> Int { Int(miles * 1_600) }

    /// Lifting at about 3.5 METs, less the 1 MET already in maintenance.
    static func liftCalories(minutes: Int, pounds: Double) -> Double {
        pounds * kgPerPound * 2.5 * Double(minutes) / 60
    }

    private struct Item {
        var kind: HealthWorkout.Kind
        var start: Date
        var calories: Double
        var steps: Int
    }

    /// Workout calories, plus the steps they already account for. A workout that is both logged
    /// here and in Apple Health (same kind, starting within 3 hours) counts once.
    static func workouts(logged: [WorkoutSession], health: [HealthWorkout], pounds: Double)
        -> (calories: Double, steps: Int) {
        var items: [Item] = []
        for session in logged {
            if session.liftMinutes > 0 {
                items.append(Item(kind: .strength, start: session.date,
                                  calories: liftCalories(minutes: session.liftMinutes, pounds: pounds), steps: 0))
            }
            if let cardio = session.cardio, cardio.miles > 0 {
                items.append(Item(kind: .cardio, start: session.date,
                                  calories: runCalories(miles: cardio.miles, pounds: pounds),
                                  steps: cardio.phoneCountedSteps ? runSteps(miles: cardio.miles) : 0))
            }
        }
        var calories = 0.0
        var steps = 0
        for workout in health {
            let match = items.indices
                .filter { items[$0].kind == workout.kind && abs(items[$0].start.timeIntervalSince(workout.start)) <= 3 * 3600 }
                .min { abs(items[$0].start.timeIntervalSince(workout.start)) < abs(items[$1].start.timeIntervalSince(workout.start)) }
            var counted = workout.activeCalories
            if let match {
                if counted <= 0 { counted = items[match].calories }
                items.remove(at: match)
            }
            // With no calories to add, leave its steps in the walking total.
            if counted > 0 {
                calories += counted
                steps += workout.steps
            }
        }
        for item in items {
            calories += item.calories
            steps += item.steps
        }
        return (calories, steps)
    }

    /// Where steps will probably end up: the planned pace for whatever is left of an 8am-11pm day.
    static func expectedSteps(actual: Int, planned: Int, hour: Double) -> Int {
        let remaining = min(max((23 - hour) / 15, 0), 1)
        return min(actual + Int(Double(planned) * remaining), max(planned, actual))
    }

    /// `hour` is the current time for today, or nil for a finished day (uses the real step count).
    static func budget(profile: Profile, pounds: Double, activity: DayActivity,
                       logged: [WorkoutSession], plannedSteps: Int, hour: Double?) -> Budget {
        let done = workouts(logged: logged, health: activity.workouts, pounds: pounds)
        let expected = hour.map { expectedSteps(actual: activity.steps, planned: plannedSteps, hour: $0) } ?? activity.steps
        let walking = max(expected - done.steps, 0)
        let adjustment = Double(walking - profile.referenceSteps) * caloriesPerStep(pounds: pounds)
        return Budget(maintenance: profile.maintenance,
                      stepAdjustment: Int(adjustment.rounded()),
                      workoutCalories: Int(done.calories.rounded()),
                      goalAdjustment: profile.goalAdjustment,
                      expectedSteps: expected,
                      expectedWalkingSteps: walking)
    }
}

/// How to split what is left across the meals still to come.
struct RationLine: Identifiable, Equatable {
    var title: String
    var calories: Int
    var hour: Double
    var isEvent = false
    var id: String { title }
}

enum Rationer {
    static func ration(remaining: Int, eaten: [MealSlot], plan: DayPlan?, hour: Double) -> [RationLine] {
        var slots = MealSlot.allCases.filter { !eaten.contains($0) && $0.hour + 2 > hour }
        var lines: [RationLine] = []
        var left = max(remaining, 0)

        if let plan, plan.hasEvent {
            let slot = MealSlot.at(hour: plan.eventHour)
            // Once food is logged for that meal the event has happened.
            if !eaten.contains(slot), plan.eventHour + 2 > hour {
                slots.removeAll { $0 == slot }
                let held = min(plan.eventCalories, left)
                left -= held
                lines.append(RationLine(title: plan.eventName.isEmpty ? slot.title : plan.eventName,
                                        calories: held, hour: plan.eventHour, isEvent: true))
            }
        }
        // A snack stays a snack. Anything above that goes to the other meals, or to the meal out.
        let snackCap = 300.0
        var pool = Double(left)
        var weight = slots.reduce(0) { $0 + $1.weight }
        if slots.contains(.snack), pool * MealSlot.snack.weight / weight > snackCap, slots.count > 1 || !lines.isEmpty {
            slots.removeAll { $0 == .snack }
            lines.append(RationLine(title: MealSlot.snack.title, calories: Int(snackCap), hour: MealSlot.snack.hour))
            pool -= snackCap
            weight -= MealSlot.snack.weight
            if slots.isEmpty { lines[0].calories += Int(pool) }
        }
        for slot in slots {
            let share = pool * slot.weight / weight
            lines.append(RationLine(title: slot.title, calories: Int((share / 10).rounded(.down)) * 10, hour: slot.hour))
        }
        return lines.sorted { $0.hour < $1.hour }
    }
}
