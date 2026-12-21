import Charts
import SwiftUI

struct TrendsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case month = "1M", quarter = "3M", year = "1Y", all = "All"
        var id: String { rawValue }
        var days: Int? { switch self { case .month: 30; case .quarter: 90; case .year: 365; case .all: nil } }
    }
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    var now: Date
    @State private var range = Range.month
    @State private var importing = false
    @State private var addingWeight = false
    @State private var newWeight = ""
    @State private var checkingIn = false

    private var start: Date {
        range.days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) } ?? .distantPast
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ScoreCard(now: now)
                    weightCard
                    BalanceCard(now: now, since: start)
                    sleepCard
                }.padding()
            }
            .background(Color(.systemGroupedBackground))
            // Pinned, so the weight and sleep ranges stay in reach however far you scroll.
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Range", selection: $range) { ForEach(Range.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
                    .background(.bar)
            }
            .navigationTitle("Trends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Add weight", systemImage: "scalemass") { newWeight = ""; addingWeight = true }
                        Button("Log sleep", systemImage: "bed.double") { checkingIn = true }
                        Button("Import weight history", systemImage: "square.and.arrow.down") { importing = true }
                    } label: { Label("Add", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $importing) { WeightImportView() }
            .sheet(isPresented: $checkingIn) { CheckInView(day: now) }
            .alert("Today's weight", isPresented: $addingWeight) {
                TextField("Pounds", text: $newWeight).keyboardType(.decimalPad)
                Button("Save") {
                    if let pounds = Double(newWeight.replacingOccurrences(of: ",", with: ".")), (70...500).contains(pounds) { store.addWeights([WeightEntry(date: Date(), pounds: pounds)]) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private var weightCard: some View {
        let all = WeightTrend.merge(store.data.weights, health.weights)
        // Smooth over everything first, so the line doesn't change shape with the range.
        let trend = WeightTrend.smoothed(all).filter { $0.date >= start }
        let raw = all.filter { $0.date >= start }
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("Weight").font(.headline)
                Spacer()
                NavigationLink("All entries") { WeightListView() }.font(.subheadline)
            }
            if let last = trend.last, let first = trend.first {
                Text("\(last.pounds.formatted(.number.precision(.fractionLength(1)))) lb").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text(weightCaption(change: last.pounds - first.pounds, all: all)).font(.subheadline).foregroundStyle(.secondary)
                Chart {
                    ForEach(raw) { PointMark(x: .value("Date", $0.date), y: .value("Pounds", $0.pounds)).foregroundStyle(.secondary.opacity(0.35)).symbolSize(14) }
                    ForEach(trend) { LineMark(x: .value("Date", $0.date), y: .value("Pounds", $0.pounds)).foregroundStyle(Color.accentColor).lineStyle(.init(lineWidth: 2.5)) }
                }
                .chartYScale(domain: .automatic(includesZero: false)).frame(height: 200)
                Text("Dots are weigh-ins. The line smooths out daily water changes.").font(.caption).foregroundStyle(.secondary)
            } else if all.isEmpty {
                Text("Add a weight, or import the history you've been writing down.").foregroundStyle(.secondary)
                Button("Import weight history") { importing = true }.buttonStyle(.bordered)
            } else { Text("No weigh-ins in this range.").foregroundStyle(.secondary) }
        }
    }

    private func weightCaption(change: Double, all: [WeightEntry]) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))
        var text = "\(change.formatted(style)) lb over this range"
        if let weekly = WeightTrend.weeklyChange(all, now: now) { text += ", \(weekly.formatted(style)) lb a week lately" }
        return text
    }

    @ViewBuilder private var sleepCard: some View {
        let nights = store.data.sleep.filter { $0.awake >= start }.sorted { $0.awake < $1.awake }
        let week = Sleep.recent(store.data.sleep, days: 7, now: now)
        let target = store.data.profile.sleepTarget
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("Sleep").font(.headline)
                Spacer()
                NavigationLink("All nights") { SleepListView() }.font(.subheadline)
            }
            if nights.isEmpty {
                Text("Log your sleep in the morning check-in to see it here.").foregroundStyle(.secondary)
            } else {
                if let average = Sleep.averageHours(week) {
                    Text(hoursText(average)).font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(sleepCaption(week)).font(.subheadline).foregroundStyle(.secondary)
                }
                Chart {
                    ForEach(nights) { night in
                        BarMark(x: .value("Day", night.awake, unit: .day), y: .value("Hours", night.hours))
                            .foregroundStyle(night.hours >= target ? Color.accentColor : Color.accentColor.opacity(0.45))
                    }
                    RuleMark(y: .value("Target", target)).lineStyle(.init(lineWidth: 1, dash: [4])).foregroundStyle(.secondary)
                }.frame(height: 160)
                Text("Darker bars reached your \(target.formatted()) hour target.").font(.caption).foregroundStyle(.secondary)
                if nights.count >= 2 {
                    Divider()
                    Text("Bedtime").font(.subheadline.weight(.semibold))
                    Chart(nights) { night in
                        // Plotted upside down so later nights sit lower.
                        let minutes = -Sleep.bedtimeMinutes(night)
                        LineMark(x: .value("Day", night.awake, unit: .day), y: .value("Bedtime", minutes))
                        PointMark(x: .value("Day", night.awake, unit: .day), y: .value("Bedtime", minutes)).symbolSize(20)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis {
                        AxisMarks { value in
                            AxisGridLine()
                            AxisValueLabel { if let m = value.as(Double.self) { Text(clockText(-m)) } }
                        }
                    }.frame(height: 130)
                }
            }
        }
    }

    private func clockText(_ minutesAfterNoon: Double) -> String {
        let clock = (Int(minutesAfterNoon.rounded()) + 720) % 1440
        let date = Calendar.current.date(from: DateComponents(year: 2001, hour: clock / 60, minute: clock % 60)) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func sleepCaption(_ week: [SleepEntry]) -> String {
        var text = "Average this week"
        if let bedtime = Sleep.averageBedtime(week) { text += ", asleep around \(bedtime.formatted(date: .omitted, time: .shortened))" }
        if let spread = Sleep.bedtimeSpread(week) { text += " give or take \(spread) min" }
        return text
    }
}

struct WeightListView: View {
    @Environment(Store.self) private var store
    var body: some View {
        let entries = store.data.weights.sorted { $0.date > $1.date }
        List {
            Section {
                ForEach(entries) { entry in
                    LabeledContent(entry.date.formatted(.dateTime.month().day().year()),
                                   value: "\(entry.pounds.formatted(.number.precision(.fractionLength(1)))) lb")
                }
                .onDelete { offsets in
                    let ids = offsets.map { entries[$0].id }
                    store.data.weights.removeAll { ids.contains($0.id) }
                }
            } footer: { Text("Weights from Apple Health show on the chart but are edited in the Health app.") }
        }
        .overlay { if entries.isEmpty { ContentUnavailableView("No weights yet", systemImage: "scalemass") } }
        .navigationTitle("Weights")
    }
}

struct SleepListView: View {
    @Environment(Store.self) private var store
    var body: some View {
        let nights = store.data.sleep.sorted { $0.awake > $1.awake }
        List {
            ForEach(nights) { night in
                LabeledContent {
                    Text(hoursText(night.hours))
                } label: {
                    Text(night.awake, format: .dateTime.weekday().month().day())
                    Text("\(night.asleep.formatted(date: .omitted, time: .shortened)) to \(night.awake.formatted(date: .omitted, time: .shortened))")
                }
            }
            .onDelete { offsets in
                let ids = offsets.map { nights[$0].id }
                store.data.sleep.removeAll { ids.contains($0.id) }
            }
        }
        .overlay { if nights.isEmpty { ContentUnavailableView("No nights yet", systemImage: "bed.double") } }
        .navigationTitle("Sleep")
    }
}

/// Paste a written-down weight log and check it before it goes in.
struct WeightImportView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var kilograms = false

    var body: some View {
        let result = WeightImport.parse(text, kilograms: kilograms)
        let sorted = result.entries.sorted { $0.date < $1.date }
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 160).font(.body.monospaced()).autocorrectionDisabled()
                    Picker("Unit", selection: $kilograms) { Text("Pounds").tag(false); Text("Kilograms").tag(true) }.pickerStyle(.segmented)
                } header: { Text("Paste your log, one weigh-in per line") } footer: {
                    Text("Most date styles work: 12/3/24 165.2, 2024-12-03 165, Dec 3 2024 165. If your dates have no year, put the year on its own line above them.")
                }
                if let first = sorted.first, let last = sorted.last {
                    Section("Found \(sorted.count)") {
                        LabeledContent("From", value: describe(first))
                        LabeledContent("To", value: describe(last))
                    }
                }
                if !result.skipped.isEmpty {
                    Section("Couldn't read \(result.skipped.count)") {
                        ForEach(Array(result.skipped.prefix(30).enumerated()), id: \.offset) { Text($1).font(.callout.monospaced()) }
                    }
                }
            }
            .navigationTitle("Import weights").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { store.addWeights(result.entries); dismiss() }.disabled(result.entries.isEmpty)
                }
            }
        }
    }
    private func describe(_ e: WeightEntry) -> String {
        "\(e.date.formatted(.dateTime.month().day().year())), \(e.pounds.formatted(.number.precision(.fractionLength(1)))) lb"
    }
}
