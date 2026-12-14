import Foundation

public struct Problem: LocalizedError, Equatable {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Interval: String, Codable, CaseIterable, Sendable {
    case seconds = "10s", minute = "1m", five = "5m", fifteen = "15m", thirty = "30m", hour = "1h"
    public var label: String {
        switch self {
        case .seconds: "10 seconds"
        case .minute: "minute"
        case .five: "5 minutes"
        case .fifteen: "15 minutes"
        case .thirty: "30 minutes"
        case .hour: "hour"
        }
    }
}

public struct Widget: Codable, Equatable, Sendable {
    public var name: String
    public var title: String
    public var menu: [String]
    public var interval: Interval
    public var source: String?
    public var link: String?

    public init(_ name: String, _ title: String, _ menu: [String], _ interval: Interval = .minute,
                source: String? = nil, link: String? = nil) {
        self.name = name
        self.title = title
        self.menu = menu
        self.interval = interval
        self.source = source
        self.link = link
    }

    public static func read(_ data: Data) throws -> Widget {
        guard data.count <= 32_768, let widget = try? JSONDecoder().decode(Widget.self, from: data) else {
            throw Problem("This isn’t a Pipit widget. Choose a .pipit file or try a different description.")
        }
        return try widget.validated()
    }

    public func encoded(pretty: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { encoder.outputFormatting.insert(.prettyPrinted) }
        return try encoder.encode(validated())
    }

    private static let disallowed = CharacterSet.controlCharacters
        .union(.newlines).union(CharacterSet(charactersIn: "|\u{202a}\u{202b}\u{202c}\u{202d}\u{202e}\u{2066}\u{2067}\u{2068}\u{2069}"))

    public func validated() throws -> Widget {
        guard !name.isEmpty, name.count <= 48, name == name.trimmingCharacters(in: .whitespaces),
              name.rangeOfCharacter(from: Self.disallowed) == nil, !name.contains("{"), !name.contains("}") else {
            throw Problem("Give the widget a name of up to 48 characters.")
        }
        guard !title.isEmpty, title.count <= 140, menu.count <= 10 else {
            throw Problem("Use a short menu bar title and up to ten rows.")
        }
        var usesSource = false
        for line in [title] + menu {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty, line.count <= 220,
                  line.rangeOfCharacter(from: Self.disallowed) == nil, !line.hasPrefix("--") else {
                throw Problem("Keep each row on one line and leave out vertical bars.")
            }
            let pattern = #"\{([^{}]+)\}"#
            let regex = try NSRegularExpression(pattern: pattern)
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            let remainder = regex.stringByReplacingMatches(in: line, range: range, withTemplate: "")
            guard !remainder.contains("{"), !remainder.contains("}") else {
                throw Problem("Check the braces around each field.")
            }
            for match in regex.matches(in: line, range: range) {
                let token = ns.substring(with: match.range(at: 1))
                let parts = token.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                let field = String(parts[0])
                let arg = parts.count > 1 ? String(parts[1]) : nil
                switch field {
                case "time", "time12", "date", "weekday":
                    if let arg, TimeZone(identifier: arg) == nil {
                        throw Problem("Use a time zone like Asia/Tokyo.")
                    }
                case "days", "since":
                    guard let arg, Self.isDate(arg) else { throw Problem("Use a date like 2030-01-01.") }
                case "json", "round":
                    guard let arg, arg.range(of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*$"#, options: .regularExpression) != nil else {
                        throw Problem("Use a JSON field like {json:current.temperature_2m}.")
                    }
                    usesSource = true
                case "battery", "power", "free", "uptime", "week", "day", "year", "month", "dayBar", "yearBar",
                     "moon", "phase", "illumination", "yearDay", "daysLeft", "workday", "workBar":
                    guard arg == nil else { throw Problem("Use {\(field)} on its own.") }
                default: throw Problem("Pipit doesn’t recognize {\(String(token.prefix(40)))}.")
                }
            }
        }
        guard usesSource == (source != nil) else {
            throw Problem("Pair a JSON field with a public HTTPS address.")
        }
        if source != nil && (interval == .seconds || interval == .minute) {
            throw Problem("Choose at least five minutes between web requests.")
        }
        for url in [source, link].compactMap({ $0 }) {
            try Self.validateURL(url)
        }
        return self
    }

    private static func isDate(_ input: String) -> Bool {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        guard let date = format.date(from: input) else { return false }
        return format.string(from: date) == input
    }

    private static func validateURL(_ string: String) throws {
        // These also appear in a host's unquoted href field. Keep delimiters out.
        guard string.count <= 1024, string.range(of: #"^https://[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.[A-Za-z]{2,}([/?][a-zA-Z0-9._~:/?&=%+,-]*)?$"#, options: .regularExpression) != nil,
              let url = URL(string: string), let host = url.host?.lowercased(),
              !["local", "internal", "localhost", "home", "lan"].contains(host.components(separatedBy: ".").last ?? ""),
              string.rangeOfCharacter(from: disallowed) == nil else {
            throw Problem("Use a public HTTPS address without a port or sign-in details.")
        }
    }

    public var fileStem: String {
        let ascii = name.folding(options: [.diacriticInsensitive], locale: .current).lowercased()
        let words = ascii.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }
        return words.isEmpty ? "widget" : words.joined(separator: "-")
    }
}
