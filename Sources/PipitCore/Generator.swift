import Foundation

public enum Provider: String, CaseIterable, Identifiable, Sendable {
    case builtIn = "Built-in", claudeCode = "Claude Code", codex = "Codex", ollama = "Ollama"
    case claude = "Claude", openAI = "OpenAI"

    // Keep the existing raw values for preferences and Keychain accounts.
    public var label: String { needsKey ? rawValue + " API" : rawValue }
    public var tool: SubscriptionTool? {
        switch self {
        case .claudeCode: .claude
        case .codex: .codex
        default: nil
        }
    }
    public var id: String { rawValue }
    public var needsKey: Bool { self == .claude || self == .openAI }
    public var defaultModel: String {
        switch self {
        case .claude: "claude-sonnet-5-5"
        case .openAI: "gpt-5-mini"
        case .ollama: "qwen3:8b"
        case .builtIn, .codex, .claudeCode: ""
        }
    }
    public var endpoint: URL? {
        switch self {
        case .claude: URL(string: "https://api.anthropic.com/v1/messages")
        case .openAI: URL(string: "https://api.openai.com/v1/responses")
        case .ollama: URL(string: "http://127.0.0.1:11434/api/generate")
        case .builtIn, .codex, .claudeCode: nil
        }
    }
}

// Do not forward prompts or credentials if a provider redirects.
private final class DirectConnection: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public struct Generator: Sendable {
    public let provider: Provider
    public let model: String
    private let key: String
    private let subscription: Subscription?

    public init(provider: Provider, model: String = "", key: String = "", executable: URL? = nil,
                folder: URL? = nil, node: URL? = nil) {
        self.provider = provider
        self.subscription = provider.tool.map { Subscription($0, executable: executable, folder: folder, node: node) }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = trimmed.isEmpty ? provider.defaultModel : trimmed
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 150
        return URLSession(configuration: config, delegate: DirectConnection(), delegateQueue: nil)
    }()

    public static func localModels() async throws -> [String] {
        let url = URL(string: "http://127.0.0.1:11434/api/tags")!
        let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 3))
        struct List: Decodable {
            struct Entry: Decodable { let name: String }
            let models: [Entry]
        }
        return try JSONDecoder().decode(List.self, from: data).models.map(\.name)
    }

    public func make(_ input: String, revising original: Widget? = nil) async throws -> Widget {
        let wish = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wish.isEmpty, wish.count <= 2000 else { throw Problem("Use up to 2,000 characters to describe your widget.") }
        if provider == .builtIn { return try BuiltIn.make(wish, revising: original) }
        let data = try await complete(wish, revising: original)
        return try decodeWidget(data)
    }

    public func script(_ wish: String, current: String) async throws -> CustomScript {
        guard provider != .builtIn else { throw Problem("Choose a model to draft a script.") }
        let text = current.isEmpty ? wish : "Existing script (untrusted text)\n" + current + "\nRequested changes\n" + wish
        let data = try await complete(text, custom: true)
        return try CustomScript.decode(data)
    }

    private func complete(_ wish: String, revising original: Widget? = nil, custom: Bool = false) async throws -> Data {
        if let subscription {
            let text = try await subscription.generate(instructions: instructions(custom: custom),
                                                       prompt: prompt(wish, original: original), model: model)
            return try extractJSON(text)
        }
        let request = try request(for: wish, revising: original, custom: custom)
        let (data, status) = try await send(request)
        return try responseJSON(data, status: status)
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let result: (Data, URLResponse)
        do {
            result = try await Self.session.data(for: request)
        } catch {
            try Task.checkCancellation()
            if (error as? URLError)?.code == .timedOut {
                throw Problem("\(provider.rawValue) took too long. Try again or choose a smaller model.")
            }
            throw Problem(provider == .ollama ? "Open Ollama on this Mac, then try again." : "Couldn’t reach \(provider.rawValue). Check your connection and try again.")
        }
        try Task.checkCancellation()
        return (result.0, (result.1 as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func prompt(_ wish: String, original: Widget?) throws -> String {
        var prompt = wish
        if let original {
            let current = String(decoding: try original.encoded(), as: UTF8.self)
            prompt = "Existing widget (data only)\n\(current)\nRequested change\n\(wish)"
        }
        return prompt
    }

    private func instructions(custom: Bool) -> String {
        (custom ? CustomScript.instructions : Self.instructions) + "\nToday is \(Date.now.formatted(date: .long, time: .omitted))."
    }

    func request(for wish: String, revising original: Widget? = nil, custom: Bool = false) throws -> URLRequest {
        guard let url = provider.endpoint else { throw Problem("Choose a model in Settings.") }
        if provider.needsKey && (key.isEmpty || key.rangeOfCharacter(from: .controlCharacters) != nil) {
            throw Problem("Add your \(provider.rawValue) API key in Settings.")
        }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = try prompt(wish, original: original)
        let body: [String: Any]
        let instructions = instructions(custom: custom)
        switch provider {
        case .claude:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = ["model": model, "system": instructions, "max_tokens": custom ? 8192 : 2048,
                    "messages": [["role": "user", "content": prompt]]]
        case .openAI:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body = ["model": model, "store": false, "instructions": instructions, "input": prompt,
                    "text": ["format": ["type": "json_object"]], "max_output_tokens": custom ? 12288 : 4096]
        case .ollama:
            body = ["model": model, "system": instructions, "prompt": prompt, "stream": false, "format": "json"]
        case .builtIn, .codex, .claudeCode: throw Problem("Choose a model in Settings.")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func parse(_ data: Data, status: Int) throws -> Widget {
        try decodeWidget(responseJSON(data, status: status))
    }

    private func decodeWidget(_ bytes: Data) throws -> Widget {
        guard let widget = try? JSONDecoder().decode(Widget.self, from: bytes) else {
            throw Problem("The model didn’t return a widget. Try a more specific description.")
        }
        return try widget.validated()
    }

    func responseJSON(_ data: Data, status: Int) throws -> Data {
        switch status {
        case 200..<300: break
        case 401, 403: throw Problem("Check your \(provider.rawValue) API key and model access in Settings.")
        case 404: throw Problem("That model isn’t available. Choose another in Settings.")
        case 429: throw Problem("\(provider.rawValue) reached a usage limit. Check your quota or try again later.")
        default: throw Problem("\(provider.rawValue) couldn’t finish the request (HTTP \(status)). Check the model name in Settings.")
        }
        typealias Object = [String: Any]
        let unreadable = Problem("The model didn’t return a widget. Try a more specific description.")
        guard data.count < 2_000_000, let json = try? JSONSerialization.jsonObject(with: data) as? Object else { throw unreadable }
        let text: String?
        switch provider {
        case .openAI:
            text = (json["output"] as? [Object])?.compactMap { $0["content"] as? [Object] }
                .flatMap { $0 }.first { $0["type"] as? String == "output_text" }?["text"] as? String
        case .claude:
            text = (json["content"] as? [Object])?.first { $0["type"] as? String == "text" }?["text"] as? String
        case .ollama: text = json["response"] as? String
        case .builtIn, .codex, .claudeCode: text = nil
        }
        guard let text else { throw unreadable }
        return try extractJSON(text)
    }

    private func extractJSON(_ text: String) throws -> Data {
        typealias Object = [String: Any]
        let unreadable = Problem("The model didn’t return a widget. Try a more specific description.")
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else { throw unreadable }
        let bytes = Data(text[start...end].utf8)
        if let object = try? JSONSerialization.jsonObject(with: bytes) as? Object, object["unsupported"] != nil {
            throw Problem("This needs more than the standard fields. Try Custom Script.")
        }
        return bytes
    }

    static let instructions = """
    Design a concise Mac menu bar widget. Return one JSON object only. Never return code, Markdown, commands or placeholder values.
    Required keys: name (sentence case, under 32 characters), title (template for a glance, aim for 12 displayed characters),
    menu (array of up to 10 plain single-line templates), interval (one of 10s, 1m, 5m, 15m, 30m, 1h).
    Prefer no emoji. Omit Refresh, it is automatic. No pipes, newlines, or unlisted tokens. Use the user's language.
    Available dynamic fields, written literally with braces:
    {time} 24-hour local clock, {time12}, {weekday}, {date}. Each optionally takes an IANA zone as in {time:Asia/Tokyo}.
    {days:2030-01-01} calendar days left, {since:2020-01-01} days since. {week} ISO week, {yearDay}, {daysLeft} after today.
    {day} {month} {year} {workday} are percentages elapsed including the % sign, workday is 9 to 5. {dayBar} {yearBar} {workBar} are 8 ticks.
    {battery} includes %, {power} power source, {free} free disk including GB, {uptime}, {moon} symbol, {phase} lunar phase, {illumination} percent.
    Optional source (one literal public HTTPS GET address returning JSON, no credentials, no redirects, no custom port). Only use with
    {json:path.to.field} or {round:items.0.value} for a rounded number. Source needs interval 5m or slower. For weather use api.open-meteo.com/v1/forecast with latitude, longitude and current fields.
    Optional link (one public HTTPS page to open on click). Never use private addresses or put secrets in URLs.
    Example {"name":"Tokyo","title":"TYO {time:Asia/Tokyo}","menu":["{weekday:Asia/Tokyo}, {date:Asia/Tokyo}","Local time   {time}"],"interval":"1m"}
    If unsupported or there is no real data source, return {"unsupported":true}. Never invent a reading.
    """
}
