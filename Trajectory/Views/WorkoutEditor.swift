import SwiftUI

struct WorkoutEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var session: WorkoutSession
    @State private var newExercise = ""
    @State private var ran: Bool
    @State private var confirmDiscard = false
    private let original: WorkoutSession

    static let common = ["Bench Press", "Incline Dumbbell Press", "Overhead Press", "Lateral Raise", "Tricep Pushdown", "Squat",
                         "Deadlift", "Romanian Deadlift", "Leg Press", "Barbell Row", "Lat Pulldown", "Pull Up", "Bicep Curl"]

    init(session: WorkoutSession) {
        _session = State(initialValue: session)
        _ran = State(initialValue: session.cardio != nil)
        original = session
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Push day", text: $session.name)
                    DatePicker("Started", selection: $session.date, in: ...Date())
                    Stepper("Lifting: \(session.liftMinutes) min", value: $session.liftMinutes, in: 0...300, step: 5)
                }
                ForEach($session.exercises) { $exercise in
                    ExerciseSection(exercise: $exercise, last: Strength.last(exercise.name, before: session.date, in: others)) {
                        session.exercises.removeAll { $0.id == exercise.id }
                    }
                }
                Section("Add exercise") {
                    TextField("Exercise name", text: $newExercise).onSubmit { add(newExercise) }
                    ForEach(suggestions, id: \.self) { name in
                        Button { add(name) } label: { Label(name, systemImage: "plus.circle") }
                    }
                    if !typed.isEmpty && !suggestions.contains(where: { Strength.key($0) == Strength.key(typed) }) {
                        Button { add(typed) } label: { Label("Add \"\(typed)\"", systemImage: "plus.circle") }
                    }
                }
                Section {
                    Toggle("I also ran", isOn: $ran)
                    if ran {
                        NumberRow(title: "Distance", unit: "mi", value: Binding(
                            get: { session.cardio?.miles ?? 0 }, set: { session.cardio?.miles = min(max($0, 0), 100) }))
                        Toggle("Phone was on me", isOn: Binding(
                            get: { session.cardio?.phoneCountedSteps ?? true }, set: { session.cardio?.phoneCountedSteps = $0 }))
                    }
                } header: { Text("Run") } footer: {
                    if ran { Text("If your phone or watch counted the steps, Trajectory leaves them out of your walking total so the run isn't counted twice.") }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Workout")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: ran) { session.cardio = ran ? (session.cardio ?? Cardio(miles: 3)) : nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if session == original { dismiss() } else { confirmDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!worthSaving) }
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
            }
        }
        // A half-logged workout shouldn't vanish with a stray swipe.
        .interactiveDismissDisabled(session != original)
    }

    private var others: [WorkoutSession] { store.data.workouts.filter { $0.id != session.id } }
    private var typed: String { newExercise.trimmingCharacters(in: .whitespaces) }
    private var worthSaving: Bool {
        session.liftMinutes > 0 || session.exercises.contains { !$0.sets.isEmpty } || (session.cardio?.miles ?? 0) > 0
    }

    private var suggestions: [String] {
        let used = Set(session.exercises.map { Strength.key($0.name) })
        var seen = used
        let all = (Strength.names(in: others) + Self.common).filter { seen.insert(Strength.key($0)).inserted }
        return Array((typed.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(typed) }).prefix(5))
    }

    private func add(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Prefill with last time's sets, so logging is mostly nudging numbers.
        let last = Strength.last(name, before: session.date, in: others)
        let sets = last?.sets.map { LiftSet(pounds: $0.pounds, reps: $0.reps) } ?? [LiftSet(pounds: 0, reps: 8)]
        session.exercises.append(Exercise(name: last?.name ?? name, sets: sets))
        newExercise = ""
    }

    private func save() {
        session.exercises.removeAll { $0.sets.isEmpty }
        store.upsert(session)
        dismiss()
    }
}

private struct ExerciseSection: View {
    @Binding var exercise: Exercise
    var last: Exercise?
    var remove: () -> Void

    var body: some View {
        Section {
            ForEach($exercise.sets) { $set in
                HStack {
                    Text("Set \((exercise.sets.firstIndex { $0.id == set.id } ?? 0) + 1)").foregroundStyle(.secondary)
                    Spacer()
                    NumberField("0", value: $set.pounds).frame(width: 64).accessibilityLabel("Weight in pounds")
                    Text("lb ×").foregroundStyle(.secondary)
                    NumberField("0", value: $set.reps).frame(width: 40).accessibilityLabel("Reps")
                    Text("reps").foregroundStyle(.secondary)
                }.monospacedDigit()
            }
            .onDelete { exercise.sets.remove(atOffsets: $0) }
            Button("Add set") {
                let previous = exercise.sets.last
                exercise.sets.append(LiftSet(pounds: previous?.pounds ?? 0, reps: previous?.reps ?? 8))
            }
        } header: {
            HStack {
                Text(exercise.name)
                Spacer()
                Button("Remove", role: .destructive, action: remove).font(.caption)
            }
        } footer: {
            if let last {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last time: \(setsText(last.sets))")
                    if let next = LiftCoach.next(after: last) {
                        Text((next.pounds > 0 ? "Try \(next.pounds.formatted()) lb × \(next.reps)" : "Try \(next.reps) reps")
                             + (next.addedWeight ? ". You hit 10s, so go up." : ""))
                            .fontWeight(.semibold)
                    }
                }
            }
        }
    }
}
