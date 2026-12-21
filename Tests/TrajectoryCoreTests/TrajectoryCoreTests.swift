import XCTest
@testable import TrajectoryCore

final class TrajectoryCoreTests: XCTestCase {
    let day = Date(timeIntervalSince1970: 1_766_000_000)
    let profile = Profile()

    func budget(steps: Int, logged: [WorkoutSession] = [], health: [HealthWorkout] = [],
                planned: Int = 10_000, hour: Double? = nil) -> Budget {
        EnergyModel.budget(profile: profile, pounds: 165, activity: DayActivity(steps: steps, workouts: health),
                           logged: logged, plannedSteps: planned, hour: hour)
    }

    // MARK: Calories

    func testReferenceDayIsExactlyMaintenance() {
        XCTAssertEqual(budget(steps: 10_000).total, 2500)
    }

    func testFewerStepsLowerTheBudget() {
        XCTAssertEqual(budget(steps: 7_000).stepAdjustment, -84)
        XCTAssertGreaterThan(budget(steps: 13_000).total, 2500)
    }

    func testRunStepsAreNotCountedTwice() {
        let run = WorkoutSession(date: day, name: "Run", cardio: Cardio(miles: 3))
        let b = budget(steps: 10_000, logged: [run])
        XCTAssertEqual(b.expectedWalkingSteps, 5_200)
        XCTAssertEqual(b.workoutCalories, 361)
        XCTAssertLessThan(b.total, 2500 + 361)
    }

    func testTreadmillRunWithoutPhoneKeepsSteps() {
        let run = WorkoutSession(date: day, name: "Run", cardio: Cardio(miles: 3, phoneCountedSteps: false))
        XCTAssertEqual(budget(steps: 10_000, logged: [run]).expectedWalkingSteps, 10_000)
    }

    func testSameWorkoutInHealthAndAppCountsOnce() {
        let lift = WorkoutSession(date: day, name: "Push", liftMinutes: 60)
        let watch = HealthWorkout(kind: .strength, start: day.addingTimeInterval(-3600), activeCalories: 250, steps: 300)
        XCTAssertEqual(budget(steps: 10_000, logged: [lift], health: [watch]).workoutCalories, 250)
    }

    func testDifferentWorkoutsBothCount() {
        let lift = WorkoutSession(date: day, name: "Push", liftMinutes: 60)
        let run = HealthWorkout(kind: .cardio, start: day, activeCalories: 300, steps: 4_000)
        XCTAssertEqual(budget(steps: 10_000, logged: [lift], health: [run]).workoutCalories, 487)
    }

    func testHealthWorkoutWithoutCaloriesUsesOurEstimate() {
        let lift = WorkoutSession(date: day, name: "Push", liftMinutes: 60)
        let watch = HealthWorkout(kind: .strength, start: day, activeCalories: 0, steps: 0)
        XCTAssertEqual(budget(steps: 10_000, logged: [lift], health: [watch]).workoutCalories, 187)
    }

    func testExpectedStepsFadeToRealityOverTheDay() {
        XCTAssertEqual(EnergyModel.expectedSteps(actual: 0, planned: 10_000, hour: 8), 10_000)
        XCTAssertEqual(EnergyModel.expectedSteps(actual: 2_000, planned: 10_000, hour: 23), 2_000)
        XCTAssertEqual(EnergyModel.expectedSteps(actual: 14_000, planned: 10_000, hour: 12), 14_000)
        XCTAssertLessThan(EnergyModel.expectedSteps(actual: 2_000, planned: 10_000, hour: 20), 5_000)
    }

    // MARK: Rationing

    func testEventCaloriesAreHeldBack() {
        let plan = DayPlan(day: day, eventName: "Dinner with friends", eventHour: 18, eventCalories: 1200)
        let lines = Rationer.ration(remaining: 2500, eaten: [], plan: plan, hour: 8)
        XCTAssertEqual(lines.first { $0.isEvent }?.calories, 1200)
        XCTAssertFalse(lines.contains { $0.title == "Dinner" })
        XCTAssertLessThanOrEqual(lines.reduce(0) { $0 + $1.calories }, 2500)
        XCTAssertGreaterThan(lines.reduce(0) { $0 + $1.calories }, 2460)
    }

    func testSpareCaloriesGoToTheMealOutNotAHugeSnack() {
        let plan = DayPlan(day: day, eventName: "Dinner", eventHour: 19, eventCalories: 900)
        let lines = Rationer.ration(remaining: 1800, eaten: [.breakfast, .lunch], plan: plan, hour: 14)
        XCTAssertEqual(lines.map(\.calories), [300, 1500])
    }

    func testEatenAndPastMealsAreLeftOut() {
        let lines = Rationer.ration(remaining: 1500, eaten: [.lunch], plan: nil, hour: 14)
        XCTAssertEqual(lines.map(\.title), ["Snack", "Dinner"])
    }

    func testNothingNegativeWhenOverBudget() {
        XCTAssertTrue(Rationer.ration(remaining: -300, eaten: [], plan: nil, hour: 8).allSatisfy { $0.calories == 0 })
        XCTAssertTrue(Rationer.ration(remaining: 500, eaten: [], plan: nil, hour: 23.5).isEmpty)
    }

    // MARK: Strength

    func session(_ offset: Double, _ name: String, _ sets: [(Double, Int)]) -> WorkoutSession {
        WorkoutSession(date: day.addingTimeInterval(offset * 86_400), name: "Push",
                       exercises: [Exercise(name: name, sets: sets.map { LiftSet(pounds: $0.0, reps: $0.1) })])
    }

    func testOneRepMax() {
        XCTAssertEqual(Strength.oneRepMax(LiftSet(pounds: 185, reps: 1)), 185)
        XCTAssertEqual(Strength.oneRepMax(LiftSet(pounds: 150, reps: 10)), 200, accuracy: 0.01)
    }

    func testRecordsIgnoreCaseAndFirstAttempts() {
        let first = session(0, "Bench Press", [(135, 8)])
        let second = session(7, "bench press ", [(145, 8)])
        let third = session(14, "Bench Press", [(135, 5)])
        let all = [first, second, third]
        XCTAssertEqual(Strength.records(in: first, history: all), [])
        XCTAssertEqual(Strength.records(in: second, history: all).count, 1)
        XCTAssertEqual(Strength.records(in: third, history: all), [])
        XCTAssertEqual(Strength.names(in: all).count, 1)
        XCTAssertEqual(Strength.history(of: "BENCH PRESS", in: all).count, 3)
    }

    func testBodyweightExercisesTrackReps() {
        let all = [session(0, "Pull Up", [(0, 8)]), session(7, "Pull Up", [(0, 11), (0, 9)])]
        XCTAssertEqual(Strength.history(of: "Pull Up", in: all).map(\.value), [8, 11])
        XCTAssertEqual(Strength.records(in: all[1], history: all), ["Pull Up"])
    }

    // MARK: Weight

    func testWeeklyChange() {
        let entries = (0..<15).map { WeightEntry(date: day.addingTimeInterval(Double($0) * 86_400), pounds: 170 - Double($0) / 7) }
        let now = entries.last!.date
        XCTAssertEqual(WeightTrend.weeklyChange(entries, now: now)!, -1, accuracy: 0.001)
        XCTAssertNil(WeightTrend.weeklyChange(Array(entries.prefix(3)), now: now))
    }

    func testSmoothingDampsASpikeAndForgetsOldData() {
        let spike = [0.0, 1, 2].map { WeightEntry(date: day.addingTimeInterval($0 * 86_400), pounds: $0 == 2 ? 175 : 170) }
        XCTAssertLessThan(WeightTrend.smoothed(spike).last!.pounds, 171)
        let gap = [0.0, 200].map { WeightEntry(date: day.addingTimeInterval($0 * 86_400), pounds: $0 == 0 ? 150 : 170) }
        XCTAssertEqual(WeightTrend.smoothed(gap).last!.pounds, 170, accuracy: 0.1)
    }

    func testMergeKeepsHandEnteredWeight() {
        let mine = WeightEntry(date: day, pounds: 165), health = WeightEntry(date: day.addingTimeInterval(60), pounds: 166)
        XCTAssertEqual(WeightTrend.merge([mine], [health]).map(\.pounds), [165])
    }

    // MARK: Sleep

    func clock(_ h: Int, _ m: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: h, minute: m))!
    }

    func testNightsEitherSideOfMidnight() {
        XCTAssertEqual(Sleep.night(asleepClock: clock(23, 30), awakeClock: clock(7), wakeDay: clock(12)).hours, 7.5)
        XCTAssertEqual(Sleep.night(asleepClock: clock(3), awakeClock: clock(10, 30), wakeDay: clock(12)).hours, 7.5)
    }

    func testBedtimeAverageCrossesMidnight() {
        let nights = [(23, 30), (0, 30), (0, 0)].map {
            Sleep.night(asleepClock: clock($0.0, $0.1), awakeClock: clock(8), wakeDay: clock(12))
        }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Sleep.averageBedtime(nights)!)
        XCTAssertEqual([c.hour, c.minute], [0, 0])
        XCTAssertEqual(Sleep.bedtimeSpread(nights), 20)
    }

    // MARK: Saved data

    func testOldSavedDataStillOpens() throws {
        let data = try JSONDecoder().decode(AppData.self, from: Data(#"{"profile":{"maintenance":2600}}"#.utf8))
        XCTAssertEqual(data.profile.maintenance, 2600)
        XCTAssertEqual(data.profile.sleepTarget, 7)
        XCTAssertEqual(data.sleep, [])
    }

    func testOldDefaultReminderMovesToSevenOnce() throws {
        func hour(_ json: String) throws -> Int { try JSONDecoder().decode(AppData.self, from: Data(json.utf8)).profile.reminderHour }
        XCTAssertEqual(try hour(#"{"version":1,"profile":{"reminderHour":9,"reminderMinute":0}}"#), 7)
        XCTAssertEqual(try hour(#"{"version":1,"profile":{"reminderHour":8}}"#), 8)
        XCTAssertEqual(try hour(#"{"version":2,"profile":{"reminderHour":9}}"#), 9)
    }

    func testOldEightHourSleepTargetMovesToSevenOnce() throws {
        func target(_ json: String) throws -> Double { try JSONDecoder().decode(AppData.self, from: Data(json.utf8)).profile.sleepTarget }
        XCTAssertEqual(try target(#"{"version":2,"profile":{"sleepTarget":8}}"#), 7)
        XCTAssertEqual(try target(#"{"version":2,"profile":{"sleepTarget":9}}"#), 9)
        XCTAssertEqual(try target(#"{"version":3,"profile":{"sleepTarget":8}}"#), 8)
    }

    // MARK: Import

    func testImportReadsManyFormats() {
        let text = """
        My weights
        2024-12-01, 165.2
        12/3/24 - 164.8 lbs
        12-05-2024 164
        Dec 7, 2024: 163.5
        December 9th 2024 163 lb
        11 Dec 2024 162.5
        12/13/2024 8:30 AM 162
        2025
        1/4 161.5
        Jan 6 161
        """
        let result = WeightImport.parse(text, now: Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertEqual(result.skipped, [])
        XCTAssertEqual(result.entries.map(\.pounds), [165.2, 164.8, 164, 163.5, 163, 162.5, 162, 161.5, 161])
        let parts = result.entries.map { Calendar.current.dateComponents([.year, .month, .day], from: $0.date) }
        XCTAssertEqual(parts.map { $0.day }, [1, 3, 5, 7, 9, 11, 13, 4, 6])
        XCTAssertEqual(parts.map { $0.year }, Array(repeating: 2024, count: 7) + [2025, 2025])
    }

    func testImportReportsWhatItCannotRead() {
        let result = WeightImport.parse("1/4 161.5\n2/30/2025 160\n3/1/2025 skipped\n3/2/2025 1600",
                                        now: Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertEqual(result.entries, [])
        XCTAssertEqual(result.skipped.count, 4)
    }

    func testImportKilograms() {
        let result = WeightImport.parse("2025-01-01 75\n2025-01-02 165 lbs", kilograms: true,
                                        now: Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertEqual(result.entries[0].pounds, 165.3, accuracy: 0.1)
        XCTAssertEqual(result.entries[1].pounds, 165)
    }

    // MARK: Written-down daily balances

    func testBalanceImportReadsSignedNumbers() {
        let found = BalanceHistory.parse("2025-01-02 -400\n2025-01-03 +250\n# note\n\n2025-01-04 90\n2025-02-30 -10\nnot a line")
        XCTAssertEqual(found.entries.map(\.net), [-400, 250, 90])
        XCTAssertEqual(found.skipped, ["2025-02-30 -10", "not a line"])
    }

    func testLoggedFoodBeatsWrittenDownBalance() {
        let calendar = Calendar.current
        let a = calendar.startOfDay(for: day), b = calendar.date(byAdding: .day, value: 1, to: a)!
        let imported = [DailyBalance(day: a, net: -300), DailyBalance(day: b, net: 600)]
        let days = BalanceHistory.days(logged: [b.addingTimeInterval(3600 * 9): -100], imported: imported)
        XCTAssertEqual(days.map(\.net), [-300, -100])
        XCTAssertEqual(BalanceHistory.summary(days.map(\.net))?.average, -200)
        XCTAssertEqual(BalanceHistory.summary([-500])!.poundsPerWeek, -1, accuracy: 0.001)
        XCTAssertNil(BalanceHistory.summary([]))
    }

    func testNewBalanceReplacesThatDay() {
        let old = DailyBalance(day: day, net: 100), new = DailyBalance(day: day.addingTimeInterval(60), net: -50)
        XCTAssertEqual(BalanceHistory.merge([new], [old]).map(\.net), [-50])
    }

    func balanceDays(_ nets: [Int], from start: Date) -> [(day: Date, net: Int)] {
        let calendar = Calendar.current, first = calendar.startOfDay(for: start)
        return nets.enumerated().map { (calendar.date(byAdding: .day, value: $0.offset, to: first)!, $0.element) }
    }

    func testCheckLinesUpWhenScaleMatchesCalories() {
        let calendar = Calendar.current, start = calendar.startOfDay(for: day)
        let days = balanceDays(Array(repeating: -500, count: 28), from: start)
        // 1 lb a week down, with a little noise.
        let weights: [WeightEntry] = stride(from: 0, through: 28, by: 4).map { (i: Int) -> WeightEntry in
            let date = calendar.date(byAdding: .hour, value: i * 24 + 8, to: start)!
            let noise: Double = i % 8 == 0 ? 0.3 : -0.3
            return WeightEntry(date: date, pounds: 180 - Double(i) / 7 + noise)
        }
        let check = BalanceHistory.check(days: days, weights: weights)!
        XCTAssertEqual(check.predicted, -4, accuracy: 0.01)
        XCTAssertEqual(check.actual, -4, accuracy: 0.6)
        XCTAssertTrue(check.linesUp)
        XCTAssertTrue(check.confident)
    }

    func testCheckSpotsAScaleFallingFasterAndSkipsMissingDays() {
        let calendar = Calendar.current, start = calendar.startOfDay(for: day)
        var days = balanceDays(Array(repeating: -250, count: 20), from: start)
        days.remove(at: 5)
        let weights = [WeightEntry(date: start.addingTimeInterval(8 * 3600), pounds: 170),
                       WeightEntry(date: calendar.date(byAdding: .day, value: 14, to: start)!.addingTimeInterval(8 * 3600), pounds: 167)]
        let check = BalanceHistory.check(days: days, weights: weights)!
        XCTAssertEqual(check.spanDays, 14)
        XCTAssertEqual(check.balanceDays, 13)
        XCTAssertEqual(check.predicted, -13.0 * 250 / 3500, accuracy: 0.01)
        XCTAssertEqual(check.actual, -3, accuracy: 0.01)
        XCTAssertFalse(check.linesUp)
        XCTAssertFalse(check.confident)
        XCTAssertEqual(check.maintenanceOffset, 558)
    }

    func testCheckNeedsTwoWeighInsInsideTheBalances() {
        let start = Calendar.current.startOfDay(for: day)
        let days = balanceDays([-300, -300, -300], from: start)
        XCTAssertNil(BalanceHistory.check(days: days, weights: [WeightEntry(date: start.addingTimeInterval(3600), pounds: 170)]))
        XCTAssertNil(BalanceHistory.check(days: days, weights: [WeightEntry(date: start.addingTimeInterval(-86_400 * 30), pounds: 175),
                                                                 WeightEntry(date: start.addingTimeInterval(3600), pounds: 170)]))
    }

    /// 28 logged days and a weigh-in every 4 days, losing `perWeek` pounds a week in a straight line.
    func scaleEstimate(net: Int, perWeek: Double, loggedDays: Int = 28, current: Int = 2500) -> MaintenanceEstimate? {
        let calendar = Calendar.current, start = calendar.startOfDay(for: day)
        let days = balanceDays(Array(repeating: net, count: loggedDays), from: start)
        let weights = stride(from: 0, through: 28, by: 4).map { (i: Int) -> WeightEntry in
            WeightEntry(date: calendar.date(byAdding: .hour, value: i * 24 + 8, to: start)!, pounds: 180 - Double(i) * perWeek / 7)
        }
        return BalanceHistory.maintenanceEstimate(logged: days, weights: weights, current: current)
    }

    func testEstimateRaisesMaintenanceWhenTheScaleFallsFaster() {
        // Calories say 4 lb in 4 weeks, the scale says 6: about 250 cal a day more burned than set.
        let estimate = scaleEstimate(net: -500, perWeek: 1.5)
        XCTAssertEqual(estimate?.suggested, 2750)
        XCTAssertEqual(estimate?.change, 250)
        XCTAssertEqual(estimate?.days, 28)
        XCTAssertEqual(estimate?.weighIns, 8)
    }

    func testEstimateSettlesOnceUsed() {
        // With maintenance raised by 250, each logged day sits 250 further below it and the gap is gone.
        XCTAssertNil(scaleEstimate(net: -750, perWeek: 1.5, current: 2750))
    }

    func testEstimateLowersMaintenanceWhenTheScaleHoldsUp() {
        // Calories say 4 lb, the scale says 2: about 250 cal a day less burned than set.
        XCTAssertEqual(scaleEstimate(net: -500, perWeek: 0.5)?.suggested, 2250)
    }

    func testEstimateWaitsForTwoWeeksOfLoggedFood() {
        XCTAssertNil(scaleEstimate(net: -500, perWeek: 1.5, loggedDays: 10))
    }

    func testCoachAddsRepsThenWeight() {
        func next(_ sets: [(Double, Int)]) -> LiftCoach.Suggestion? {
            LiftCoach.next(after: Exercise(name: "Bench", sets: sets.map { LiftSet(pounds: $0.0, reps: $0.1) }))
        }
        XCTAssertEqual(next([(135, 8), (135, 7)]), .init(pounds: 135, reps: 8))
        XCTAssertEqual(next([(135, 10), (135, 11)]), .init(pounds: 140, reps: 8, addedWeight: true))
        XCTAssertEqual(next([(0, 9)]), .init(pounds: 0, reps: 10))
        XCTAssertNil(next([]))
    }

    func testDayScore() {
        func food(_ eaten: Int) -> Int {
            DayScore.make(sleepHours: nil, sleepTarget: 8, eaten: eaten, budget: 2000, protein: 140, proteinTarget: 140,
                          steps: 0, stepGoal: 10_000, trained: false, trainedDaysInPastWeek: 0).food
        }
        XCTAssertEqual(food(2000), 25)
        XCTAssertLessThan(food(600), 20)
        XCTAssertLessThan(food(2600), 20)
        XCTAssertEqual(food(0), 0)
        XCTAssertEqual(DayScore.growth([100, 0])[1], 1.01, accuracy: 1e-9)
    }

    func testWidgetMatchesTheAppAndRollsOverAtMidnight() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let pounds = 160.0
        let app = budget(steps: 4000)
        let snapshot = DaySnapshot(day: day, eaten: 500, maintenance: app.maintenance, referenceSteps: 10_000,
                                   goalAdjustment: app.goalAdjustment, workoutCalories: 0, workoutSteps: 0,
                                   caloriesPerStep: EnergyModel.caloriesPerStep(pounds: pounds), steps: 4000, stepGoal: 12_000)
        let today = snapshot.now(liveSteps: nil, at: day)
        XCTAssertEqual(today.stepsToGo, 8000)
        XCTAssertGreaterThan(snapshot.now(liveSteps: 9000, at: day).caloriesLeft, today.caloriesLeft)
        let tomorrow = snapshot.now(liveSteps: 100, at: day.addingTimeInterval(86_400))
        XCTAssertEqual(tomorrow.steps, 100)
        XCTAssertEqual(tomorrow.stepGoal, 10_000)
    }
}
