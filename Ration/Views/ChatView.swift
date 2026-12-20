import SwiftUI

struct ChatView: View {
    @Environment(Store.self) private var store
    @Environment(HealthService.self) private var health
    var now: Date
    @State private var turns: [ChatTurn] = []
    @State private var draft = ""
    @State private var working = false
    @State private var problem: String?
    @FocusState private var typing: Bool
    private let ideas = ["What should I eat for the rest of today?", "Can I fit in two slices of pizza tonight?", "Am I on track this week?"]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if turns.isEmpty {
                            Text("Ask about your food, training or sleep. Claude can see today's numbers.").foregroundStyle(.secondary)
                            ForEach(ideas, id: \.self) { idea in Button(idea) { send(idea) }.buttonStyle(.bordered) }
                        }
                        ForEach(turns) { turn in
                            Text(turn.text).textSelection(.enabled).padding(12)
                                .background(turn.role == .user ? Color.accentColor.opacity(0.18) : Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                                .frame(maxWidth: .infinity, alignment: turn.role == .user ? .trailing : .leading)
                                .id(turn.id)
                        }
                        if working { ProgressView().padding(8) }
                        if let problem { Text(problem).foregroundStyle(.red).font(.callout) }
                    }.padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: turns) { withAnimation { proxy.scrollTo(turns.last?.id, anchor: .top) } }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(alignment: .bottom) {
                    TextField("Can I eat…", text: $draft, axis: .vertical).lineLimit(1...4).focused($typing)
                        .padding(10).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 18))
                    Button { send(draft) } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(working || draft.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Send")
                }.padding(.horizontal).padding(.vertical, 8).background(.bar)
            }
            .navigationTitle("Ask")
            .toolbar { if !turns.isEmpty { Button("Clear") { turns = []; problem = nil }.disabled(working) } }
        }
    }

    private func send(_ text: String) {
        guard !working else { return }
        let question = ChatTurn(role: .user, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        turns.append(question)
        draft = ""
        problem = nil
        working = true
        typing = false
        let context = DaySummary(day: now, now: now, store: store, health: health).context(store: store, health: health, now: Date())
        Task {
            defer { working = false }
            do {
                // The last dozen messages are plenty, and the list has to start with the user.
                let recent = Array(turns.suffix(12).drop { $0.role == .assistant })
                turns.append(ChatTurn(role: .assistant, text: try await ClaudeClient().chat(recent, context: context)))
            } catch {
                // Put the question back so it can be sent again.
                turns.removeAll { $0.id == question.id }
                draft = question.text
                problem = error.localizedDescription
            }
        }
    }
}
