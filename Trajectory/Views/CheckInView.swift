import SwiftUI

/// The morning check-in: last night's sleep, then today's plan.
struct CheckInView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    @State private var logSleep = true
    @State private var asleep = Date()
    @State private var awake = Date()
    @State private var plan = DayPlan(day: Date())
    @State private var eventOn = false
    @State private var eventTime = Date()
    @State private var pounds: Double?
    @State private var working = false
    @State private var problem: String?
    @State private var loaded = false
    /// The note Claude last read, so saving doesn't ask again for the same words.
    @State private var readNote: String?

    private var night: SleepEntry { Sleep.night(asleepClock: asleep, awakeClock: awake, wakeDay: day) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Log last night's sleep", isOn: $logSleep)
                    if logSleep {
                        DatePicker("Fell asleep", selection: $asleep, displayedComponents: .hourAndMinute)
                        DatePicker("Woke up", selection: $awake, displayedComponents: .hourAndMinute)
                        LabeledContent("Slept", value: hoursText(night.hours))
                    }
                } header: { Text("Sleep") } footer: {
                    if logSleep && !(1...16).contains(night.hours) { Text("That doesn't look right. Check AM and PM.").foregroundStyle(.orange) }
                }
                Section("Weight, if you weighed in") {
                    HStack {
                        Text("Weight"); Spacer()
                        NumberField("Skip", value: $pounds)
                        Text("lb").foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextField("Push day, then dinner with Sam at 6", text: $plan.note, axis: .vertical).lineLimit(2...5)
                    Button(action: fill) {
                        if working { ProgressView() } else { Label("Tidy up and fill in with Claude", systemImage: "sparkles") }
                    }.disabled(working || plan.note.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
                } header: { Text("Today's plan") }
                Section {
                    Stepper("Steps: \(plan.steps.formatted())", value: $plan.steps, in: 0...40_000, step: 500)
                    TextField("Workout (optional)", text: $plan.workout)
                    Toggle("Meal out or with friends", isOn: $eventOn)
                    if eventOn {
                        TextField("What is it?", text: $plan.eventName)
                        DatePicker("Time", selection: $eventTime, displayedComponents: .hourAndMinute)
                        Stepper("Hold back \(plan.eventCalories) cal", value: $plan.eventCalories, in: 100...3000, step: 50)
                    }
                } footer: { Text("Workout calories are added once you log the workout or Apple Health records it.") }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: { if working { ProgressView() } else { Text("Save") } }
                        .disabled(working || (logSleep && !(1...16).contains(night.hours)) || !(pounds.map { (70...500).contains($0) } ?? true))
                }
            }
            .onAppear(perform: load)
            .onChange(of: eventOn) { if eventOn && plan.eventCalories == 0 { plan.eventCalories = 1000 } }
        }
    }

    private func clock(_ hour: Double) -> Date {
        Calendar.current.date(bySettingHour: min(max(Int(hour), 0), 23), minute: min(Int(hour.truncatingRemainder(dividingBy: 1) * 60), 59), second: 0, of: day) ?? day
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        // Start from today's entry if there is one, otherwise the most recent night.
        let last = store.sleep(on: day) ?? store.data.sleep.max { $0.awake < $1.awake }
        asleep = last?.asleep ?? clock(0)
        awake = last?.awake ?? clock(8)
        plan = store.plan(on: day) ?? DayPlan(day: day, steps: store.data.profile.referenceSteps)
        eventOn = plan.hasEvent
        eventTime = clock(plan.eventHour)
    }

    private func fill() {
        Task { await read() }
    }

    @discardableResult
    private func read() async -> Bool {
        working = true
        problem = nil
        defer { working = false }
        do {
            do {
                let result = try await ClaudeClient().readPlan(plan.note, referenceSteps: store.data.profile.referenceSteps)
                readNote = plan.note
                plan.bullets = result.bullets.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                plan.steps = min(max(result.expected_steps, 0), 40_000)
                plan.workout = result.workout
                if result.has_meal_out {
                    plan.eventName = result.meal_name
                    plan.eventCalories = min(max(result.meal_calories, 100), 3000)
                    eventTime = clock(result.meal_hour)
                }
                eventOn = result.has_meal_out
            }
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    private func save() async {
        // A new or changed note gets tidied first, if there's a key. If that fails, the note is saved as written.
        let note = plan.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty, note != readNote, note != store.plan(on: day)?.note, KeyVault.read() != nil {
            if !(await read()) { plan.bullets = nil }
        } else if note.isEmpty { plan.bullets = nil }

        if logSleep { store.setSleep(night) }
        if let pounds { store.addWeights([WeightEntry(date: Date(), pounds: pounds)]) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: eventTime)
        plan.eventHour = Double(c.hour ?? 19) + Double(c.minute ?? 0) / 60
        if !eventOn { plan.eventCalories = 0; plan.eventName = "" }
        store.setPlan(plan)
        dismiss()
    }
}

func hoursText(_ hours: Double) -> String {
    let minutes = Int((hours * 60).rounded())
    return "\(minutes / 60)h \(minutes % 60)m"
}
