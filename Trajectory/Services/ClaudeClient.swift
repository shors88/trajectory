import Foundation

enum ClaudeModel: String, CaseIterable, Identifiable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .opus: "Opus 5.5 (smartest)"
        case .sonnet: "Sonnet 5.5 (half the price)"
        case .haiku: "Haiku 5.5 (cheapest)"
        }
    }
    static let key = "claudeModel"
    static var current: ClaudeModel {
        UserDefaults.standard.string(forKey: key).flatMap(ClaudeModel.init) ?? .opus
    }
}

struct FoodEstimate: Decodable, Equatable {
    struct Item: Decodable, Equatable { var name: String; var calories: Int; var protein_g: Int }
    var name: String
    var items: [Item]
    var assumption: String
    var calories: Int { items.reduce(0) { $0 + max($1.calories, 0) } }
    var protein: Int { items.reduce(0) { $0 + max($1.protein_g, 0) } }
}

struct PlanEstimate: Decodable {
    var bullets: [String]
    var expected_steps: Int
    var workout: String
    var has_meal_out: Bool
    var meal_name: String
    var meal_hour: Double
    var meal_calories: Int
}

struct ChatTurn: Identifiable, Equatable {
    enum Role: String { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
}

enum ClaudeError: LocalizedError {
    case noKey, badKey, rateLimited, busy, refused, cutOff, offline, api(String), unreadable
    var errorDescription: String? {
        switch self {
        case .noKey: "Add your Claude API key in Settings to use this."
        case .badKey: "Claude didn't accept that API key. Check it in Settings."
        case .rateLimited: "Too many requests right now. Try again in a minute."
        case .busy: "Claude is busy right now. Try again in a minute."
        case .refused: "Claude couldn't help with that one. Try wording it differently."
        case .cutOff: "The answer got cut off. Try a shorter question."
        case .offline: "Couldn't reach Claude. Check your connection."
        case .api(let message): "Claude API: \(message)"
        case .unreadable: "Couldn't read Claude's answer. Try again."
        }
    }
}

/// Calls the Claude Messages API directly over HTTPS (there is no official Swift SDK).
struct ClaudeClient {
    var model = ClaudeModel.current

    func estimateFood(_ text: String, photo: Data? = nil) async throws -> FoodEstimate {
        let item = Self.object(["name": ["type": "string"], "calories": ["type": "integer"], "protein_g": ["type": "integer"]])
        let schema = Self.object([
            "name": ["type": "string", "description": "Short name for the whole meal, under 40 characters"],
            "items": ["type": "array", "items": item],
            "assumption": ["type": "string", "description": "The portion or prep assumption that matters most, one short sentence"],
        ])
        return try await decode(system: """
            Estimate calories and protein for food someone ate. Split it into items. Use published numbers for \
            named restaurants and brands when you know them, and typical real-world portions otherwise, including \
            cooking oil and sauces. Give your best single estimate, neither padded nor lowballed. With a photo, \
            judge portions from what's visible, and use any note to settle what the photo can't show.
            """, text: text, photo: photo, schema: schema)
    }

    func readPlan(_ text: String, referenceSteps: Int) async throws -> PlanEstimate {
        let schema = Self.object([
            "bullets": ["type": "array", "items": ["type": "string"],
                        "description": "The plan as 2 to 6 short bullets in clean plain English"],
            "expected_steps": ["type": "integer"],
            "workout": ["type": "string", "description": "Planned workout in a few words, empty if none"],
            "has_meal_out": ["type": "boolean"],
            "meal_name": ["type": "string", "description": "Such as 'Dinner with Sam', empty if none"],
            "meal_hour": ["type": "number", "description": "24-hour clock, 18.5 is 6:30pm, 0 if none"],
            "meal_calories": ["type": "integer", "description": "Sensible calories to hold back for it, 0 if none"],
        ])
        return try await decode(system: """
            Turn someone's plan for today into numbers for a calorie tracker. Their usual day is \
            \(referenceSteps) steps; use that unless the plan suggests otherwise. Include steps from a run only if \
            they say they will do it. A run or workout that is a maybe adds no steps. Also rewrite the plan as bullets: fix typos and slang, keep every time, number and food, \
            keep their meaning, no filler, no advice, no markdown symbols, each bullet under 15 words. \
            A meal out means a restaurant, party or meal with other people.
            """, text: text, schema: schema)
    }

    func chat(_ turns: [ChatTurn], context: String) async throws -> String {
        try await send(system: """
            You are the assistant inside Trajectory, one person's private health tracker. Answer from their real \
            numbers below. Lead with the answer, keep it to a few short sentences, and use plain text without \
            markdown. When they ask if they can eat something, estimate it and say what it leaves for the rest of \
            the day. Suggest sustainable choices: don't encourage skipping meals, crash dieting, or exercising to \
            make up for food. If something sounds like a medical issue or an unhealthy relationship with food, \
            say so kindly and suggest talking to a professional.

            \(context)
            """, messages: turns.map { ["role": $0.role.rawValue, "content": $0.text] }, schema: nil)
    }

    // MARK: Request

    private static func object(_ properties: [String: Any]) -> [String: Any] {
        ["type": "object", "properties": properties, "required": properties.keys.sorted(), "additionalProperties": false]
    }

    private func decode<T: Decodable>(system: String, text: String, photo: Data? = nil, schema: [String: Any]) async throws -> T {
        var content: Any = text
        if let photo {
            let image: [String: Any] = ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                                                   "data": photo.base64EncodedString()]]
            content = [image, ["type": "text", "text": text.isEmpty ? "Estimate what's in this photo." : text]]
        }
        let reply = try await send(system: system, messages: [["role": "user", "content": content]], schema: schema)
        do { return try JSONDecoder().decode(T.self, from: Data(reply.utf8)) } catch { throw ClaudeError.unreadable }
    }

    private struct Reply: Decodable {
        struct Block: Decodable { var type: String; var text: String? }
        var content: [Block]
        var stop_reason: String?
    }
    private struct Failure: Decodable {
        struct Detail: Decodable { var message: String }
        var error: Detail
    }

    private func send(system: String, messages: [[String: Any]], schema: [String: Any]?) async throws -> String {
        guard let key = KeyVault.read() else { throw ClaudeError.noKey }
        // These are quick lookups, so low effort keeps them fast and cheap.
        var output: [String: Any] = ["effort": "low"]
        if let schema { output["format"] = ["type": "json_schema", "schema": schema] }
        var body: [String: Any] = ["model": model.rawValue, "max_tokens": 16_000, "system": system,
                                   "messages": messages, "output_config": output]
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if model != .haiku {
            // If a safety filter wrongly declines, the API retries on another model. Haiku has no such fallback.
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch is CancellationError {
            throw CancellationError()
        } catch { throw ClaudeError.offline }

        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 401, 403: throw ClaudeError.badKey
        case 429: throw ClaudeError.rateLimited
        case 500...: throw ClaudeError.busy
        case let code:
            throw ClaudeError.api((try? JSONDecoder().decode(Failure.self, from: data))?.error.message ?? "error \(code)")
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ClaudeError.unreadable }
        if reply.stop_reason == "refusal" { throw ClaudeError.refused }
        if reply.stop_reason == "max_tokens" { throw ClaudeError.cutOff }
        let text = reply.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw ClaudeError.unreadable }
        return text
    }
}
