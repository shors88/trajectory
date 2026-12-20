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
                Section { BudgetHeader(summary: summary, proteinTarget: store.data.profile.proteinTarget) }
                if daysBack == 0 {
                    if summary.plan == nil || store.sleep(on: now) == nil {
                        Section {
                            Button { checkingIn = true } label: {
                                Label("Do your morning check-in", systemImage: "sun.horizon")
                            }
                        }
                    }
                    if !summary.rations.isEmpty { rationSection(summary) }
                }
                foodSection(summary)
                BudgetBreakdown(summary: summary)
                if let plan = summary.plan { planSection(plan) }
            }
            .navigationTitle(title)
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

    private func rationSection(_ summary: DaySummary) -> some View {
        Section(summary.fullDay.total > summary.budget.total
                ? "How to split the day, at \(summary.fullDay.expectedSteps.formatted()) steps" : "How to split what's left") {
            ForEach(summary.rations) { line in
                HStack {
                    Label(line.title, systemImage: line.isEvent ? "person.2" : "circle.dotted")
                    Spacer()
                    Text("\(line.calories) cal").monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private func foodSection(_ summary: DaySummary) -> some View {
        Section("Eaten") {
            if summary.foods.isEmpty { Text("Nothing logged yet").foregroundStyle(.secondary) }
            ForEach(summary.foods) { food in
                Button { editing = food } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(food.name).foregroundStyle(.primary)
                            Text("\(food.slot.title) · \(food.protein) g protein").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(food.calories)").monospacedDigit().foregroundStyle(.primary)
                    }
                }.tint(.primary)
            }
            .onDelete { offsets in
                let ids = offsets.map { summary.foods[$0].id }
                store.data.foods.removeAll { ids.contains($0.id) }
            }
        }
    }

    private func planSection(_ plan: DayPlan) -> some View {
        Section("Plan") {
            if !plan.note.isEmpty { Text(plan.note) }
            if !plan.workout.isEmpty { LabeledContent("Workout", value: plan.workout) }
            LabeledContent("Steps", value: plan.steps.formatted())
            if daysBack == 0 { Button("Edit check-in") { checkingIn = true } }
        }
    }
}

struct BudgetHeader: View {
    var summary: DaySummary
    var proteinTarget: Int

    var body: some View {
        let over = summary.remaining < 0
        let progress = min(max(Double(summary.eaten) / Double(max(summary.budget.total, 1)), 0), 1)
        VStack(spacing: 16) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 16)
                Circle().trim(from: 0, to: progress)
                    .stroke(over ? Color.orange : Color.accentColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(abs(summary.remaining).formatted()).font(.system(size: 46, weight: .bold, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text(over ? "cal over" : "cal left").foregroundStyle(.secondary)
                }.padding(24)
            }
            .frame(width: 190, height: 190)
            .accessibilityElement(children: .combine)
            if summary.fullDay.total > summary.budget.total {
                Text("\((summary.fullDay.total - summary.eaten).formatted()) cal left if you finish on about \(summary.fullDay.expectedSteps.formatted()) steps")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if summary.hour != nil && summary.activity.steps == 0 {
                Text("No steps from Apple Health yet. If you've been walking, check Health > your picture > Apps > Trajectory.")
                    .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            HStack {
                stat("Eaten", "\(summary.eaten.formatted())")
                stat("Budget", "\(summary.budget.total.formatted())")
                stat("Protein", "\(summary.protein)/\(proteinTarget) g")
                stat("Steps", summary.activity.steps.formatted())
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct BudgetBreakdown: View {
    var summary: DaySummary
    var body: some View {
        Section {
            row("Maintenance", summary.budget.maintenance, sign: false)
            row("Steps", summary.budget.stepAdjustment)
            row("Workouts", summary.budget.workoutCalories)
            if summary.budget.goalAdjustment != 0 { row("Goal", summary.budget.goalAdjustment) }
        } header: { Text("Where your budget comes from") } footer: { Text(footnote) }
    }

    private var footnote: String {
        let b = summary.budget
        var text = summary.hour != nil
            ? "Counts the \(b.expectedSteps.formatted()) steps you've taken so far, so it goes up as you walk."
            : "Based on \(b.expectedSteps.formatted()) steps."
        if b.expectedWalkingSteps < b.expectedSteps {
            text += " About \((b.expectedSteps - b.expectedWalkingSteps).formatted()) of those count under workouts instead, so they aren't added twice."
        }
        return text
    }

    private func row(_ title: String, _ value: Int, sign: Bool = true) -> some View {
        LabeledContent(title) {
            Text(value, format: .number.sign(strategy: sign ? .always(includingZero: false) : .automatic)).monospacedDigit()
        }
    }
}
