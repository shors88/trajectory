import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    @Environment(Reminders.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ClaudeModel.key) private var model = ClaudeModel.opus.rawValue
    @State private var key = ""
    @State private var hasKey = KeyVault.read() != nil
    @State private var backup: URL?
    @State private var restoring = false
    @State private var pending: AppData?
    @State private var message: String?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                EnergySection()
                Section("Morning check-in") {
                    Toggle("Daily notification", isOn: $store.data.profile.reminderOn)
                    if store.data.profile.reminderOn {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                    if reminders.blocked { Text("Notifications are off for Trajectory. Turn them on in the iPhone's Settings app.").foregroundStyle(.orange) }
                    Stepper("Sleep target: \(store.data.profile.sleepTarget.formatted()) h", value: $store.data.profile.sleepTarget, in: 5...11, step: 0.5)
                }
                Section {
                    if hasKey {
                        LabeledContent("API key", value: "Saved")
                        Button("Remove key", role: .destructive) { KeyVault.write(""); hasKey = false }
                    } else {
                        SecureField("Paste your API key", text: $key)
                        Button("Save key") {
                            if KeyVault.write(key) { hasKey = KeyVault.read() != nil } else { message = "Couldn't save the key." }
                            key = ""
                        }.disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Picker("Model", selection: $model) { ForEach(ClaudeModel.allCases) { Text($0.title).tag($0.rawValue) } }
                } header: { Text("Claude") } footer: {
                    Text("Used for food estimates, reading your plan and the Ask tab. The key stays in this iPhone's Keychain. When you use these, what you type goes to Anthropic, and Ask also sends today's food, steps, workouts, weight trend and sleep average.")
                }
                Section {
                    Button("Check Apple Health access") { Task { await health.connect(); await health.refresh(Date()); await health.refreshWeights() } }
                    if let problem = health.problem { Text(problem).foregroundStyle(.red) }
                } header: { Text("Apple Health") } footer: {
                    Text("If steps stay at 0, open the Health app, tap your picture, then Apps, then Trajectory, and turn everything on.")
                }
                Section {
                    if let backup { ShareLink("Share backup file", item: backup) } else {
                        Button("Make a backup") { do { backup = try store.backupFile() } catch { message = error.localizedDescription } }
                    }
                    Button("Restore from a backup") { restoring = true }
                } header: { Text("Your data") } footer: {
                    Text("Reinstalling from Xcode keeps your data. Deleting the app erases it, so make a backup first.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: store.data.profile.reminderOn) { reschedule() }
            .onChange(of: store.data.profile.reminderHour) { reschedule() }
            .onChange(of: store.data.profile.reminderMinute) { reschedule() }
            .onChange(of: store.data) { backup = nil }
            .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in
                do { pending = try Store.readBackup(result.get()) } catch { message = "That file isn't a Trajectory backup." }
            }
            .alert("Replace everything with this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { data in
                Button("Replace", role: .destructive) { store.data = data }
                Button("Cancel", role: .cancel) {}
            } message: { data in
                Text("It has \(data.foods.count) foods, \(data.workouts.count) workouts, \(data.weights.count) weights and \(data.sleep.count) nights. What's in the app now will be erased.")
            }
            .alert("Trajectory", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: store.data.profile.reminderHour, minute: store.data.profile.reminderMinute, second: 0, of: Date()) ?? Date()
        } set: {
            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
            store.data.profile.reminderHour = c.hour ?? 9
            store.data.profile.reminderMinute = c.minute ?? 0
        }
    }

    private func reschedule() { Task { await reminders.schedule(store.data.profile) } }
}
