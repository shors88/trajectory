import SwiftUI
import WidgetKit

enum AppTab: String { case today, train, trends, chat }

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    @Environment(Reminders.self) private var reminders
    @Environment(\.scenePhase) private var phase
    @AppStorage("welcomed") private var welcomed = false
    @State private var tab = RootView.startTab
    @State private var now = Date()

    private static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    private static var startTab: AppTab {
        UserDefaults.standard.string(forKey: "tab").flatMap(AppTab.init) ?? .today
    }

    private var snapshot: DaySnapshot {
        DaySummary(day: now, now: now, store: store, health: health).snapshot(profile: store.data.profile)
    }

    var body: some View {
        @Bindable var reminders = reminders
        @Bindable var store = store
        TabView(selection: $tab) {
            TodayView(now: now).tabItem { Label("Today", systemImage: "fork.knife") }.tag(AppTab.today)
            TrainView().tabItem { Label("Train", systemImage: "dumbbell") }.tag(AppTab.train)
            TrendsView(now: now).tabItem { Label("Trends", systemImage: "chart.xyaxis.line") }.tag(AppTab.trends)
            ChatView(now: now).tabItem { Label("Ask", systemImage: "bubble.left.and.text.bubble.right") }.tag(AppTab.chat)
        }
        .onChange(of: snapshot, initial: true) { _, latest in
            guard !Self.isDemo else { return }
            latest.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
        .sheet(isPresented: $reminders.openCheckIn) { CheckInView(day: Date()) }
        .fullScreenCover(isPresented: Binding(get: { !welcomed && !Self.isDemo }, set: { welcomed = !$0 })) {
            WelcomeView { welcomed = true; Task { await start() } }
        }
        .alert("Heads up", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") {}
        } message: { Text(store.problem ?? "") }
        .task {
            if !Self.isDemo { store.importInbox(); store.importBalanceInbox() }
            if welcomed && !Self.isDemo { await start() }
        }
        .onChange(of: phase) {
            guard phase == .active else { return }
            now = Date()
            if !Self.isDemo { store.importInbox(); store.importBalanceInbox() }
            Task { await refresh() }
        }
        // Keeps the day and the step projection current while the app stays open.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Date()
                if phase == .active { await health.refresh(now) }
            }
        }
    }

    private func start() async {
        await health.connect()
        await reminders.schedule(store.data.profile)
        await refresh()
    }

    private func refresh() async {
        guard welcomed else { return }
        await health.refresh(Date())
        await health.refreshWeights()
    }
}

/// First launch: the few numbers the maths needs.
struct WelcomeView: View {
    @Environment(Store.self) private var store
    var done: () -> Void

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Text("Trajectory works out how much you can eat today from your steps, workouts and plans.")
                }
                EnergySection()
                Section("Current weight") {
                    NumberRow(title: "Weight", unit: "lb", value: $store.data.profile.fallbackPounds)
                }
                Section {
                    Text("Next, allow Apple Health (steps, workouts, weight) and notifications for the morning check-in.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Welcome")
            .safeAreaInset(edge: .bottom) {
                Button(action: done) { Text("Continue").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).padding()
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .interactiveDismissDisabled()
    }
}

struct EnergySection: View {
    @Environment(Store.self) private var store
    var body: some View {
        @Bindable var store = store
        Section {
            Stepper("Maintenance: \(store.data.profile.maintenance) cal", value: $store.data.profile.maintenance, in: 1200...5000, step: 25)
            Stepper("At \(store.data.profile.referenceSteps.formatted()) steps", value: $store.data.profile.referenceSteps, in: 0...30_000, step: 500)
            Picker("Goal", selection: $store.data.profile.goalAdjustment) {
                Text("Lose ~2 lb a week (−1,000)").tag(-1000)
                Text("Lose ~1½ lb a week (−750)").tag(-750)
                Text("Lose ~1 lb a week (−500)").tag(-500)
                Text("Lose ~½ lb a week (−250)").tag(-250)
                Text("Maintain").tag(0)
                Text("Gain ~½ lb a week (+250)").tag(250)
            }
            Stepper("Protein target: \(store.data.profile.proteinTarget) g", value: $store.data.profile.proteinTarget, in: 0...300, step: 5)
        } header: { Text("Calories") } footer: {
            Text("Maintenance is what you eat to stay the same weight on a day with that many steps and no workout."
                 + (store.data.profile.goalAdjustment <= -750
                    ? " This is a fast pace. If your lifts, sleep or energy drop, switch to a slower one." : ""))
        }
    }
}

struct NumberRow: View {
    var title: String
    var unit: String
    @Binding var value: Double
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            NumberField(title, value: $value).frame(maxWidth: 110)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}
