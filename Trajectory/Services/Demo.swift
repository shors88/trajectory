#if DEBUG
import Foundation

/// Made-up data for screenshots and trying the app in the simulator (launch argument `-demo`). Never saved over real data.
@MainActor
enum Demo {
    static func activity() -> DayActivity { DayActivity(steps: 6_240) }

    static func data() -> AppData {
        let calendar = Calendar.current, now = Date()
        func at(_ back: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.date(byAdding: .day, value: -back, to: now)!)!
        }
        var data = AppData()
        data.foods = [FoodEntry(date: at(0, 9), name: "Oatmeal and banana", calories: 420, protein: 14, slot: .breakfast),
                      FoodEntry(date: at(0, 13), name: "Chicken burrito bowl", calories: 710, protein: 52, slot: .lunch)]
        data.savedMeals = [SavedMeal(name: "Protein shake", calories: 220, protein: 40)]
        data.plans = [DayPlan(day: now, note: "Push day, then dinner with Sam at 7", bullets: ["Push day at the gym", "Dinner with Sam at 7pm", "Aim for 10,000 steps"], workout: "Push day",
                              eventName: "Dinner with Sam", eventHour: 19, eventCalories: 900)]
        for back in stride(from: 700, through: 0, by: -3) {
            let wave = sin(Double(back) * 1.7) * 1.1
            data.weights.append(WeightEntry(date: at(back, 8), pounds: 158 + Double(700 - back) / 700 * 11 + wave))
        }
        for back in 0..<60 {
            let minutes = 20 + Int(Double(back) * 0.9) + Int(sin(Double(back) * 2.3) * 25)
            let bed = calendar.date(byAdding: .minute, value: minutes, to: at(back, 0))!
            data.sleep.append(SleepEntry(asleep: bed, awake: at(back, 8, 10)))
        }
        for week in 0..<10 {
            let top = 155.0 - Double(week) * 2.5
            data.workouts.append(WorkoutSession(date: at(week * 7, 11), name: "Push day", liftMinutes: 60, exercises: [
                Exercise(name: "Bench Press", sets: [LiftSet(pounds: top, reps: 6), LiftSet(pounds: top, reps: 5), LiftSet(pounds: top - 10, reps: 8)]),
                Exercise(name: "Overhead Press", sets: [LiftSet(pounds: top - 60, reps: 8), LiftSet(pounds: top - 60, reps: 7)]),
            ], cardio: week % 2 == 0 ? Cardio(miles: 3) : nil))
        }
        // Older days written down by hand, before food was logged in the app.
        for back in 2..<30 where back % 9 != 0 {
            data.balances.append(DailyBalance(day: calendar.startOfDay(for: at(back, 12)), net: Int(sin(Double(back) * 1.3) * 700) - 250))
        }
        return data
    }
}
#endif
