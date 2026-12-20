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
                    Section {
                        ForEach(names, id: \.self) { name in
                            NavigationLink { ExerciseView(name: name) } label: { ExerciseRow(name: name) }
                        }
                    } header: { Text("Strength") } footer: {
                        Text("Each exercise's best set becomes an estimated one-rep max, so 6 reps at 40 and 8 reps at 36 are compared fairly.")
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
                    Button { editing = WorkoutSession(date: Date(), name: "") } label: { Label("Log workout", systemImage: "plus") }
                }
            }
            .sheet(item: $editing) { WorkoutEditor(session: $0) }
        }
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
        HStack(spacing: 12) {
            Text(name)
            Spacer()
            if history.count > 1 {
                Chart(history) { LineMark(x: .value("Date", $0.date), y: .value("Strength", $0.value)) }
                    .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false))
                    .frame(width: 70, height: 30)
            }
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
