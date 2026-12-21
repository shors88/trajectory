import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    var now: Date
    @State private var daysBack = 0
    @State private var editing: FoodEntry?
    @State private var adding = false
    @State private var checkingIn = false
    @State private var settings = false

    private var day: Date { Calendar.current.date(byAdding: .day, value: -daysBack, to: now) ?? now }
    private var title: String {
        switch daysBack {
        case 0: "Today"
        case 1: "Yesterday"
        default: day.formatted(.dateTime.weekday(.abbreviated).month().day())
        }
    }

    var body: some View {
        let summary = DaySummary(day: day, now: now, store: store, health: health)
        NavigationStack {
            List {
                Section {
                    NavigationLink { BudgetDetail(summary: summary) } label: {
                        BudgetHeader(summary: summary, proteinTarget: store.data.profile.proteinTarget)
                    }
                }
                if daysBack == 0, summary.plan == nil || store.sleep(on: now) == nil {
                    Section {
                        Button { checkingIn = true } label: {
                            Label("Do your morning check-in", systemImage: "sun.horizon.fill").font(.body.weight(.semibold))
                        }
                    }
                }
                foodSection(summary)
                if let plan = summary.plan {
                    Section {
                        NavigationLink { PlanDetail(plan: plan, canEdit: daysBack == 0) { checkingIn = true } } label: {
                            Label { VStack(alignment: .leading, spacing: 2) {
                                Text("Plan")
                                Text(planLine(plan)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            } } icon: { Image(systemName: "list.bullet").foregroundStyle(Color.accentColor) }
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { daysBack += 1 } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous day")
                    Button { daysBack -= 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(daysBack == 0).accessibilityLabel("Next day")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { adding = true } label: { Label("Log food", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal).padding(.bottom, 8)
            }
            .refreshable { await health.refresh(day) }
            .task(id: daysBack) { await health.refresh(day) }
            .sheet(isPresented: $adding) { FoodEditor(day: day) }
            .sheet(item: $editing) { FoodEditor(day: day, existing: $0) }
            .sheet(isPresented: $checkingIn) { CheckInView(day: now) }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }

    private func planLine(_ plan: DayPlan) -> String {
        var parts: [String] = []
        if !plan.workout.isEmpty { parts.append(plan.workout) }
        if plan.hasEvent { parts.append(plan.eventName.isEmpty ? "Meal out" : plan.eventName) }
        parts.append("\(plan.steps.formatted()) steps")
        return parts.joined(separator: " · ")
    }

    private func foodSection(_ summary: DaySummary) -> some View {
        Section {
            if summary.foods.isEmpty { Text("Nothing logged yet").foregroundStyle(.secondary) }
            ForEach(summary.foods) { food in
                Button { editing = food } label: {
                    HStack(spacing: 12) {
                        Image(systemName: food.slot.symbol).foregroundStyle(.secondary).frame(width: 22)
                        Text(food.name).foregroundStyle(.primary).lineLimit(1)
                        Spacer()
                        Text("\(food.calories)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }.tint(.primary)
            }
            .onDelete { offsets in
                let ids = offsets.map { summary.foods[$0].id }
                store.data.foods.removeAll { ids.contains($0.id) }
            }
        } header: {
            HStack {
                Text("Eaten")
                Spacer()
                if !summary.foods.isEmpty { Text("\(summary.eaten.formatted()) cal").monospacedDigit() }
            }
        }
    }
}

private extension MealSlot {
    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .snack: "carrot"
        case .dinner: "moon.stars"
        }
    }
}

/// The plan from the morning check-in.
struct PlanDetail: View {
    var plan: DayPlan
    var canEdit: Bool
    var edit: () -> Void

    var body: some View {
        List {
            if let bullets = plan.bullets, !bullets.isEmpty {
                Section { ForEach(bullets, id: \.self) { Label($0, systemImage: "circle.fill").labelStyle(Bullet()) } }
            } else if !plan.note.isEmpty { Section { Text(plan.note) } }
            Section {
                if !plan.workout.isEmpty { LabeledContent("Workout", value: plan.workout) }
                LabeledContent("Step goal", value: plan.steps.formatted())
                if plan.hasEvent { LabeledContent(plan.eventName.isEmpty ? "Meal out" : plan.eventName, value: "\(plan.eventCalories.formatted()) cal") }
            }
            if canEdit { Section { Button("Edit check-in", action: edit) } }
        }
        .navigationTitle("Plan").navigationBarTitleDisplayMode(.inline)
    }

    private struct Bullet: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                configuration.icon.font(.system(size: 5)).foregroundStyle(.secondary)
                configuration.title
            }
        }
    }
}

/// How the day's number adds up, one tap behind the summary.
struct BudgetDetail: View {
    var summary: DaySummary
    var body: some View {
        List {
            if summary.fullDay.total > summary.budget.total {
                Section {
                    Text("\((summary.fullDay.total - summary.eaten).formatted()) cal left if you finish on about \(summary.fullDay.expectedSteps.formatted()) steps")
                }
            }
            BudgetBreakdown(summary: summary)
        }
        .navigationTitle("Today's budget").navigationBarTitleDisplayMode(.inline)
    }
}

struct BudgetHeader: View {
    var summary: DaySummary
    var proteinTarget: Int

    var body: some View {
        let over = summary.remaining < 0
        let progress = min(max(Double(summary.eaten) / Double(max(summary.budget.total, 1)), 0), 1)
        let stepGoal = summary.plan?.steps ?? max(summary.fullDay.expectedSteps, 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 11)
                    Circle().trim(from: 0, to: progress)
                        .stroke(over ? Color.orange : Color.accentColor, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(abs(summary.remaining).formatted()).font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                        Text(over ? "cal over" : "cal left").font(.caption).foregroundStyle(.secondary)
                    }.padding(14)
                }
                .frame(width: 124, height: 124)
                VStack(alignment: .leading, spacing: 8) {
                    stat("Eaten", summary.eaten.formatted())
                    stat("Budget", summary.budget.total.formatted())
                    stat("Protein", "\(summary.protein) / \(proteinTarget) g")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Steps", systemImage: "figure.walk").font(.subheadline)
                    Spacer()
                    Text("\(summary.activity.steps.formatted()) / \(stepGoal.formatted())").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: min(Double(summary.activity.steps) / Double(max(stepGoal, 1)), 1)).tint(Color.accentColor)
            }
            if summary.hour != nil && summary.activity.steps == 0 {
                Text("No steps from Apple Health yet. If you've been walking, check Health > your picture > Apps > Trajectory.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct BudgetBreakdown: View {
    @Environment(Store.self) private var store
    var summary: DaySummary

    var body: some View {
        let b = summary.budget, profile = store.data.profile
        Section {
            row("A normal day (\(profile.referenceSteps.formatted()) steps)", b.maintenance, sign: false)
            row(b.stepAdjustment >= 0 ? "Walking more than that" : "Walking less than that", b.stepAdjustment)
            if b.workoutCalories != 0 { row("Workouts", b.workoutCalories) }
            if b.goalAdjustment != 0 { row("Eating less to hit your goal", b.goalAdjustment) }
            LabeledContent("You can eat") { Text(b.total.formatted()).monospacedDigit().bold() }
        } header: { Text("How today's number adds up") } footer: {
            Text("The walking line moves as your steps do. A normal day is what you burn at your usual steps, set in Settings.")
        }
    }

    private func row(_ title: String, _ value: Int, sign: Bool = true) -> some View {
        LabeledContent(title) {
            Text(value, format: .number.sign(strategy: sign ? .always(includingZero: false) : .automatic)).monospacedDigit()
        }
    }
}
