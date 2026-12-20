import Foundation
import Observation

/// Owns the saved data. Everything lives in one JSON file on the phone.
@MainActor @Observable
final class Store {
    var data: AppData { didSet { if data != oldValue { save() } } }
    /// Set when something went wrong with saving or opening the file.
    var problem: String?
    private let url: URL

    init(url: URL = Store.defaultURL, seed: AppData? = nil) {
        self.url = url
        if let seed { data = seed; return }
        guard let raw = try? Data(contentsOf: url) else {
            data = AppData()
            if FileManager.default.fileExists(atPath: url.path) {
                problem = "Your saved data couldn't be opened. Close Trajectory and try again before logging anything."
            }
            return
        }
        do {
            data = try Store.decoder.decode(AppData.self, from: raw)
        } catch {
            // Never overwrite a file we couldn't read: move it aside first.
            data = AppData()
            let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            problem = "Your saved data couldn't be read, so Trajectory started fresh. The old file was kept as \(aside.lastPathComponent)."
        }
    }

    nonisolated static var defaultURL: URL { URL.documentsDirectory.appending(path: "trajectory.json") }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()
    static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()

    private func save() {
        do {
            try Store.encoder.encode(data).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            problem = "Couldn't save: \(error.localizedDescription)"
        }
    }

    /// A weight log copied into the app's Documents folder from a computer is read once, then removed.
    func importInbox(_ file: URL = URL.documentsDirectory.appending(path: "weight-import.txt")) {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let found = WeightImport.parse(text)
        guard !found.entries.isEmpty else { return }
        addWeights(found.entries)
        // Keep the file if the save failed or a line couldn't be read.
        if problem == nil, found.skipped.isEmpty { try? FileManager.default.removeItem(at: file) }
    }

    /// Past daily balances ("2025-03-04 -450" per line) copied into Documents from a computer, read once.
    func importBalanceInbox(_ file: URL = URL.documentsDirectory.appending(path: "balance-import.txt")) {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let found = BalanceHistory.parse(text)
        guard !found.entries.isEmpty else { return }
        addBalances(found.entries)
        if problem == nil, found.skipped.isEmpty { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: Backup

    func backupFile() throws -> URL {
        let name = "trajectory-backup-\(Date().formatted(.iso8601.year().month().day())).json"
        let file = URL.temporaryDirectory.appending(path: name)
        try Store.encoder.encode(data).write(to: file, options: .atomic)
        return file
    }

    static func readBackup(_ file: URL) throws -> AppData {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        return try decoder.decode(AppData.self, from: Data(contentsOf: file))
    }

    // MARK: Looking things up by day

    func foods(on day: Date) -> [FoodEntry] {
        data.foods.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
    func workouts(on day: Date) -> [WorkoutSession] {
        data.workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
    func plan(on day: Date) -> DayPlan? {
        data.plans.first { Calendar.current.isDate($0.day, inSameDayAs: day) }
    }
    func sleep(on day: Date) -> SleepEntry? {
        data.sleep.first { Calendar.current.isDate($0.awake, inSameDayAs: day) }
    }

    // MARK: Changes

    func upsert(_ food: FoodEntry) {
        if let i = data.foods.firstIndex(where: { $0.id == food.id }) { data.foods[i] = food } else { data.foods.append(food) }
    }
    func upsert(_ workout: WorkoutSession) {
        if let i = data.workouts.firstIndex(where: { $0.id == workout.id }) { data.workouts[i] = workout } else { data.workouts.append(workout) }
    }
    func setPlan(_ plan: DayPlan) {
        data.plans.removeAll { Calendar.current.isDate($0.day, inSameDayAs: plan.day) }
        data.plans.append(plan)
    }
    func setSleep(_ night: SleepEntry) {
        data.sleep.removeAll { Calendar.current.isDate($0.awake, inSameDayAs: night.awake) }
        data.sleep.append(night)
    }
    /// One weight per day; a new one replaces that day's.
    func addWeights(_ entries: [WeightEntry]) {
        data.weights = WeightTrend.merge(entries, data.weights)
    }
    /// One balance per day; a new one replaces that day's.
    func addBalances(_ entries: [DailyBalance]) {
        data.balances = BalanceHistory.merge(entries, data.balances)
    }
    func saveMeal(_ food: FoodEntry) {
        data.savedMeals.removeAll { $0.name.lowercased() == food.name.lowercased() }
        data.savedMeals.insert(SavedMeal(name: food.name, calories: food.calories, protein: food.protein), at: 0)
    }
}
