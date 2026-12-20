import Foundation

enum MealSlot: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, snack, dinner
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Typical hour of the day, used to work out which meals are still to come.
    var hour: Double {
        switch self {
        case .breakfast: 9
        case .lunch: 13
        case .snack: 16
        case .dinner: 19
        }
    }
    /// Share of a day's calories this meal usually gets.
    var weight: Double {
        switch self {
        case .breakfast: 0.25
        case .lunch: 0.32
        case .snack: 0.10
        case .dinner: 0.33
        }
    }
    static func at(hour: Double) -> MealSlot {
        switch hour {
        case ..<4: .snack
        case 4..<11: .breakfast
        case 11..<15: .lunch
        case 15..<17.5: .snack
        default: .dinner
        }
    }
}

struct FoodEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var name: String
    var calories: Int
    var protein: Int = 0
    var slot: MealSlot
}

struct SavedMeal: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var calories: Int
    var protein: Int = 0
}

struct WeightEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var pounds: Double
}

/// One night, filed under the day you woke up.
struct SleepEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var asleep: Date
    var awake: Date
    var hours: Double { max(awake.timeIntervalSince(asleep), 0) / 3600 }
}

struct LiftSet: Codable, Identifiable, Equatable {
    var id = UUID()
    var pounds: Double
    var reps: Int
}

struct Exercise: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var sets: [LiftSet]
}

struct Cardio: Codable, Equatable {
    var miles: Double
    /// Whether the phone was carried, so its step count already includes this run.
    var phoneCountedSteps = true
}

struct WorkoutSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var name: String
    var liftMinutes: Int = 0
    var exercises: [Exercise] = []
    var cardio: Cardio?
}

/// A workout you repeat: just the exercise names, in order. Weights come from last time.
struct WorkoutTemplate: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var exercises: [String]
}

struct DayPlan: Codable, Equatable {
    var day: Date
    var note: String = ""
    /// The note tidied into short bullets by Claude, when it has been.
    var bullets: [String]?
    var steps: Int = 10_000
    var workout: String = ""
    /// A meal out: calories are held back for it.
    var eventName: String = ""
    var eventHour: Double = 19
    var eventCalories: Int = 0
    var hasEvent: Bool { eventCalories > 0 }
}

struct Profile: Codable, Equatable {
    var maintenance: Int = 2500
    /// The step count the maintenance number already includes.
    var referenceSteps: Int = 10_000
    /// Negative to lose weight, positive to gain.
    var goalAdjustment: Int = 0
    var proteinTarget: Int = 140
    var sleepTarget: Double = 7
    var fallbackPounds: Double = 165
    var reminderHour: Int = 7
    var reminderMinute: Int = 0
    var reminderOn = true
}

/// Everything the app saves.
struct AppData: Codable, Equatable {
    var version = 3
    var profile = Profile()
    var foods: [FoodEntry] = []
    var savedMeals: [SavedMeal] = []
    var weights: [WeightEntry] = []
    var workouts: [WorkoutSession] = []
    var plans: [DayPlan] = []
    var sleep: [SleepEntry] = []
    var templates: [WorkoutTemplate] = []
    /// Daily balances written down before food was logged here.
    var balances: [DailyBalance] = []
}

// Missing fields fall back to defaults, so data saved by an older build always opens in a newer one.
extension AppData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        let saved = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile) ?? profile
        // Version 2 moved the default check-in from 9am to 7am. A time picked by hand stays.
        if saved < 2, profile.reminderHour == 9, profile.reminderMinute == 0 { profile.reminderHour = 7 }
        // Version 3 lowered the default sleep target from 8 to 7 hours.
        if saved < 3, profile.sleepTarget == 8 { profile.sleepTarget = 7 }
        templates = try c.decodeIfPresent([WorkoutTemplate].self, forKey: .templates) ?? []
        foods = try c.decodeIfPresent([FoodEntry].self, forKey: .foods) ?? []
        savedMeals = try c.decodeIfPresent([SavedMeal].self, forKey: .savedMeals) ?? []
        weights = try c.decodeIfPresent([WeightEntry].self, forKey: .weights) ?? []
        workouts = try c.decodeIfPresent([WorkoutSession].self, forKey: .workouts) ?? []
        plans = try c.decodeIfPresent([DayPlan].self, forKey: .plans) ?? []
        sleep = try c.decodeIfPresent([SleepEntry].self, forKey: .sleep) ?? []
        balances = try c.decodeIfPresent([DailyBalance].self, forKey: .balances) ?? []
    }
}

extension Profile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        maintenance = try c.decodeIfPresent(Int.self, forKey: .maintenance) ?? maintenance
        referenceSteps = try c.decodeIfPresent(Int.self, forKey: .referenceSteps) ?? referenceSteps
        goalAdjustment = try c.decodeIfPresent(Int.self, forKey: .goalAdjustment) ?? goalAdjustment
        proteinTarget = try c.decodeIfPresent(Int.self, forKey: .proteinTarget) ?? proteinTarget
        sleepTarget = try c.decodeIfPresent(Double.self, forKey: .sleepTarget) ?? sleepTarget
        fallbackPounds = try c.decodeIfPresent(Double.self, forKey: .fallbackPounds) ?? fallbackPounds
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? reminderHour
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? reminderMinute
        reminderOn = try c.decodeIfPresent(Bool.self, forKey: .reminderOn) ?? reminderOn
    }
}

/// A workout recorded in Apple Health.
struct HealthWorkout: Equatable {
    enum Kind { case strength, cardio }
    var kind: Kind
    var start: Date
    var activeCalories: Double
    /// Steps counted while it was happening.
    var steps: Int
}

struct DayActivity: Equatable {
    var steps: Int = 0
    var workouts: [HealthWorkout] = []
}
