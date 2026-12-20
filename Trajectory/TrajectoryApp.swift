import SwiftUI

@main
struct TrajectoryApp: App {
    @State private var store: Store
    @State private var health: HealthService
    @State private var reminders = Reminders()

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            _store = State(initialValue: Store(url: .temporaryDirectory.appending(path: "demo.json"), seed: Demo.data()))
            _health = State(initialValue: HealthService(sample: Demo.activity()))
            return
        }
        #endif
        _store = State(initialValue: Store())
        _health = State(initialValue: HealthService())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(health)
                .environment(reminders)
        }
    }
}
