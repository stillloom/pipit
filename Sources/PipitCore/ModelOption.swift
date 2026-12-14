import Foundation

public struct ModelOption: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let title: String

    public init(_ id: String, _ title: String? = nil) {
        self.id = id
        self.title = title ?? id
    }

    static let gpt: [Self] = [
        .init("gpt-6.3-astra", "GPT-6.3 Astra"),
        .init("gpt-6.2-sol", "GPT-6.2 Sol"),
        .init("gpt-6.1-terra", "GPT-6.1 Terra"),
        .init("gpt-6-luna", "GPT-6 Luna")
    ]

    static func codexCatalog(_ data: Data) throws -> [Self] {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                let slug: String
                let display_name: String?
                let visibility: String?
                let priority: Int?
            }
            let models: [Entry]
        }
        let catalog = try JSONDecoder().decode(Catalog.self, from: data)
        return catalog.models
            .filter { $0.visibility == "list" && Subscription.validModel($0.slug) }
            .sorted { ($0.priority ?? .max) < ($1.priority ?? .max) }
            .map { entry in
                let title = entry.display_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let label = title.isEmpty || title.count > 80 || title.contains(where: \.isNewline) ? entry.slug : title
                return Self(entry.slug, label.replacingOccurrences(of: #"^(GPT-[0-9.]+)-"#,
                                                                  with: "$1 ", options: .regularExpression))
            }
    }
}

public extension Provider {
    /// Keep saved IDs selectable even while a tool is offline or refreshing its catalog.
    func modelOptions(discovered: [ModelOption] = [], including selection: String) -> [ModelOption] {
        var options: [ModelOption]
        switch self {
        case .builtIn:
            return []
        case .codex:
            options = [ModelOption("", "Codex default")] + (discovered.isEmpty ? ModelOption.gpt : discovered)
        case .claudeCode:
            options = [.init("", "Claude Code default"), .init("sonnet", "Sonnet"), .init("opus", "Opus"),
                       .init("fable", "Fable"), .init("haiku", "Haiku")]
        case .claude:
            options = [.init("claude-sonnet-5-5", "Sonnet 5.5"), .init("claude-opus-5-5", "Opus 5.5"),
                       .init("claude-fable-5-2", "Fable 5.2"), .init("claude-haiku-5-5", "Haiku 5.5")]
        case .openAI:
            options = ModelOption.gpt + [.init("gpt-5-mini", "GPT-5 mini")]
        case .ollama:
            options = selection.isEmpty ? [.init("", "Choose a model")] + discovered : discovered
        }
        if !selection.isEmpty { options.append(.init(selection)) }
        var seen = Set<String>()
        return options.filter { seen.insert($0.id).inserted }
    }
}
