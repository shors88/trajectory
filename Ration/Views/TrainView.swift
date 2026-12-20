import Charts
import SwiftUI

struct TrainView: View {
    @Environment(Store.self) private var store
    @State private var editing: WorkoutSession?

    private var sessions: [WorkoutSession] { store.data.workouts.sorted { $0.date > $1.date } }

    var body: some View {
        NavigationStack {
            List {
                let names = Strength.names(in: sessions)
                if !names.isEmpty {
                    Section("Strength") {
                        ForEach(names, id: \.self) { name in
                            NavigationLink { ExerciseView(name: name) } label: { ExerciseRow(name: name) }
                        }
                    }
                }
                Section("Workouts") {
                    if sessions.isEmpty { Text("Log your first workout and your progress shows up here.").foregroundStyle(.secondary) }
                    ForEach(sessions) { session in
                        Button { editing = session } label: { SessionRow(session: session) }.tint(.primary)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { sessions[$0].id }
                        store.data.workouts.removeAll { ids.contains($0.id) }
                    }
                }
            }
            .navigationTitle("Train")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Empty workout") { editing = WorkoutSession(date: Date(), name: "") }
                        // Repeating a workout starts from last time's weights.
                        ForEach(recentNames, id: \.self) { name in
                            Button("Repeat \(name)") { repeatLast(name) }
                        }
                    } label: { Label("Log workout", systemImage: "plus") }
                }
            }
            .sheet(item: $editing) { WorkoutEditor(session: $0) }
        }
    }

    private var recentNames: [String] {
        var seen = Set<String>()
        return Array(sessions.map(\.name).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(6))
    }

    private func repeatLast(_ name: String) {
        guard let last = sessions.first(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        // Fresh ids, so editing the copy can't touch the original.
        let exercises = last.exercises.map { e in Exercise(name: e.name, sets: e.sets.map { LiftSet(pounds: $0.pounds, reps: $0.reps) }) }
        editing = WorkoutSession(date: Date(), name: last.name, liftMinutes: last.liftMinutes, exercises: exercises, cardio: last.cardio)
    }
}

private struct SessionRow: View {
    @Environment(Store.self) private var store
    var session: WorkoutSession
    var body: some View {
        let records = Strength.records(in: session, history: store.data.workouts)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(session.name.isEmpty ? "Workout" : session.name).font(.headline)
                Spacer()
                Text(session.date, format: .dateTime.month().day()).foregroundStyle(.secondary)
            }
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
            if !records.isEmpty {
                Label("New best: \(records.joined(separator: ", "))", systemImage: "trophy.fill").font(.caption).foregroundStyle(.orange)
            }
        }
    }
    private var detail: String {
        var parts: [String] = []
        let sets = session.exercises.reduce(0) { $0 + $1.sets.count }
        if !session.exercises.isEmpty { parts.append("\(session.exercises.count) exercise\(session.exercises.count == 1 ? "" : "s"), \(sets) set\(sets == 1 ? "" : "s")") }
        if session.liftMinutes > 0 { parts.append("\(session.liftMinutes) min") }
        if let cardio = session.cardio { parts.append("\(cardio.miles.formatted()) mi run") }
        return parts.joined(separator: " · ")
    }
}

private struct ExerciseRow: View {
    @Environment(Store.self) private var store
    var name: String
    var body: some View {
        let history = Strength.history(of: name, in: store.data.workouts)
        let unit = Strength.isBodyweight(name, in: store.data.workouts) ? "reps" : "lb"
        HStack {
            Text(name)
            Spacer()
            if let last = history.last {
                VStack(alignment: .trailing) {
                    Text("\(Int(last.value.rounded())) \(unit)").monospacedDigit()
                    if let first = history.first, history.count > 1 {
                        let change = Int((last.value - first.value).rounded())
                        Text("\(change >= 0 ? "+" : "−")\(abs(change)) since \(first.date.formatted(.dateTime.month().day()))")
                            .font(.caption).foregroundStyle(change >= 0 ? Color.accentColor : .secondary)
                    }
                }
            }
        }
    }
}

struct ExerciseView: View {
    @Environment(Store.self) private var store
    var name: String
    var body: some View {
        let history = Strength.history(of: name, in: store.data.workouts)
        let bodyweight = Strength.isBodyweight(name, in: store.data.workouts)
        List {
            Section {
                Chart(history) { point in
                    LineMark(x: .value("Date", point.date), y: .value(bodyweight ? "Reps" : "Pounds", point.value))
                    PointMark(x: .value("Date", point.date), y: .value(bodyweight ? "Reps" : "Pounds", point.value))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 220).padding(.vertical, 8)
            } header: { Text(bodyweight ? "Best set (reps)" : "Estimated one-rep max (lb)") } footer: {
                if !bodyweight { Text("Worked out from your best set each session, so 5 reps and 10 reps can be compared.") }
            }
            Section("Every session") {
                ForEach(sets, id: \.0) { date, sets in
                    LabeledContent(date.formatted(.dateTime.month().day().year()), value: sets)
                }
            }
        }
        .navigationTitle(name)
    }
    private var sets: [(Date, String)] {
        store.data.workouts.sorted { $0.date > $1.date }.compactMap { session in
            let found = session.exercises.filter { Strength.key($0.name) == Strength.key(name) }.flatMap(\.sets)
            return found.isEmpty ? nil : (session.date, setsText(found))
        }
    }
}

func setsText(_ sets: [LiftSet]) -> String {
    sets.map { $0.pounds > 0 ? "\($0.pounds.formatted())×\($0.reps)" : "\($0.reps)" }.joined(separator: ", ")
}
