import Foundation

/// One menu description for the AppKit status item and its in-window preview.
public struct WidgetMenuContent: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var text: String
        public var color: String?
        public var link: URL?
        public var refresh = false
        public var children: [Row] = []
        public var isSeparator: Bool { text.isEmpty }

        mutating func append(_ row: Row, depth: Int) {
            if depth > 0, let last = children.indices.last, !children[last].isSeparator {
                children[last].append(row, depth: depth - 1)
            } else {
                children.append(row)
            }
        }
    }

    public let title: String
    public let color: String?
    public let rows: [Row]

    public init(output: Output, link: String?) {
        title = output.title
        color = nil
        var items = output.rows.dropLast().map { Row(text: $0) }
        if let link, !items.isEmpty { items[items.count - 1].link = URL(string: link) }
        if !items.isEmpty { items.append(Row(text: "")) }
        items.append(Row(text: output.rows.last ?? "Refresh", refresh: true))
        rows = items
    }

    public init(scriptOutput data: Data) throws {
        guard data.count <= 256 * 1024, let text = String(data: data, encoding: .utf8) else {
            throw Problem("Print up to 256 KB of UTF-8 text.")
        }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first, first != "---", !Self.row(first).text.isEmpty else {
            throw Problem("The script didn’t print a menu bar title.")
        }
        guard lines.count <= 502 else { throw Problem("Keep the menu under 500 rows.") }
        let heading = Self.row(first)
        title = String(heading.text.prefix(80))
        color = heading.color
        var root = Row(text: "")
        var hasRefresh = false
        for var line in lines.dropFirst().drop(while: { $0 != "---" }).dropFirst() {
            var depth = 0
            while line.hasPrefix("--"), line != "---", depth < 8 {
                line.removeFirst(2)
                depth += 1
            }
            let item = line == "---" ? Row(text: "") : Self.row(line)
            if item.isSeparator && line != "---" { continue }
            if depth == 0 && item.refresh { hasRefresh = true }
            root.append(item, depth: depth)
        }
        if !hasRefresh {
            if root.children.last?.isSeparator == false { root.children.append(Row(text: "")) }
            root.children.append(Row(text: "Refresh", refresh: true))
        }
        rows = root.children
    }

    // Parse only display attributes and direct user actions. Never evaluate a
    // shell command, an AppleScript or a file URL supplied by a menu row.
    private static func row(_ line: String) -> Row {
        let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let label = parts[0].trimmingCharacters(in: .whitespaces).prefix(512)
        var item = Row(text: label.components(separatedBy: .controlCharacters).joined())
        guard parts.count == 2 else { return item }
        for attribute in parts[1].split(whereSeparator: \.isWhitespace) {
            let pair = attribute.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let value = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            switch pair[0] {
            case "color": item.color = String(value.lowercased().prefix(32))
            case "refresh": item.refresh = value == "true"
            case "href":
                if value.count <= 2048, let url = URL(string: value), url.scheme?.lowercased() == "https",
                   url.host?.isEmpty == false, url.user == nil, url.password == nil { item.link = url }
            default: break
            }
        }
        return item
    }
}
