import Foundation
import HealthKit
import Observation

/// Reads steps, workouts and weight from Apple Health. Never writes to it.
@MainActor @Observable
final class HealthService {
    private(set) var activity: [Date: DayActivity] = [:]
    private(set) var weights: [WeightEntry] = []
    var problem: String?
    private let store = HKHealthStore()
    private let frozen: Bool

    private let steps = HKQuantityType(.stepCount)
    private let energy = HKQuantityType(.activeEnergyBurned)
    private let mass = HKQuantityType(.bodyMass)

    /// Pass sample data to skip Apple Health, for demos.
    init(sample: DayActivity? = nil) {
        frozen = sample != nil
        if let sample { activity[Calendar.current.startOfDay(for: Date())] = sample }
    }

    func activity(on day: Date) -> DayActivity { activity[Calendar.current.startOfDay(for: day)] ?? DayActivity() }

    /// iOS doesn't tell apps whether read access was refused, so a refusal just looks like no data.
    func connect() async {
        guard !frozen else { return }
        guard HKHealthStore.isHealthDataAvailable() else { problem = "Apple Health isn't available on this device."; return }
        do {
            try await store.requestAuthorization(toShare: [], read: [steps, energy, mass, HKObjectType.workoutType()])
            problem = nil
        } catch {
            problem = "Apple Health: \(error.localizedDescription)"
        }
    }

    func refresh(_ day: Date) async {
        guard !frozen, HKHealthStore.isHealthDataAvailable() else { return }
        let start = Calendar.current.startOfDay(for: day)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return }
        do {
            var result = DayActivity(steps: Int(try await sum(steps, .count(), start, end)))
            let found = try await HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate))],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
            for workout in found {
                result.workouts.append(HealthWorkout(
                    kind: Self.strengthTypes.contains(workout.workoutActivityType) ? .strength : .cardio,
                    start: workout.startDate,
                    activeCalories: workout.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0,
                    steps: Int(try await sum(steps, .count(), workout.startDate, workout.endDate))))
            }
            activity[start] = result
        } catch {
            // Keep the last good numbers. This also happens while the phone is locked.
        }
    }

    func refreshWeights() async {
        guard !frozen, HKHealthStore.isHealthDataAvailable() else { return }
        let found = try? await HKSampleQueryDescriptor(predicates: [.quantitySample(type: mass)],
                                                       sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        if let found {
            weights = found.map { WeightEntry(id: $0.uuid, date: $0.startDate, pounds: $0.quantity.doubleValue(for: .pound())) }
        }
    }

    private static let strengthTypes: Set<HKWorkoutActivityType> =
        [.traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining]

    /// Health merges phone and watch here, so steps aren't double counted.
    private func sum(_ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date) async throws -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        do {
            let result = try await HKStatisticsQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: predicate), options: .cumulativeSum).result(for: store)
            return result?.sumQuantity()?.doubleValue(for: unit) ?? 0
        } catch let error as HKError where error.code == .errorNoData {
            return 0
        }
    }
}
