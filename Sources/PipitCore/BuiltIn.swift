import Foundation

// A small offline vocabulary for the first run. Unknown requests stay on this Mac.
enum BuiltIn {
    private static let catalog = Files.builtins
    private static let cities: [String: String] = {
        var result = [String: String]()
        for zone in TimeZone.knownTimeZoneIdentifiers.sorted() {
            if let city = zone.split(separator: "/").last {
                result[city.replacingOccurrences(of: "_", with: " ").lowercased()] = zone
            }
        }
        let aliases = ["delhi": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "bengaluru": "Asia/Kolkata",
                       "bangalore": "Asia/Kolkata", "india": "Asia/Kolkata", "nyc": "America/New_York",
                       "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles",
                       "boston": "America/New_York", "utc": "Etc/UTC", "gmt": "Etc/GMT",
                       "osaka": "Asia/Tokyo", "beijing": "Asia/Shanghai", "tokyo": "Asia/Tokyo",
                       "california": "America/Los_Angeles", "paris": "Europe/Paris", "kolkata": "Asia/Kolkata"]
        return result.merging(aliases) { _, alias in alias }
    }()

    static func make(_ wish: String, revising original: Widget?) throws -> Widget {
        let text = wish.lowercased()
        func contains(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        let twelve = contains("12-hour", "12 hour", "am/pm")
        let field = twelve ? "time12" : "time"
        let matches = cities.compactMap { name, zone -> (String, String, String.Index)? in
            guard name.count >= 3, let match = text.range(of: name),
                  (match.lowerBound == text.startIndex || !text[text.index(before: match.lowerBound)].isLetter),
                  (match.upperBound == text.endIndex || !text[match.upperBound].isLetter) else { return nil }
            return (name.uppercased() == "UTC" || name == "gmt" ? name.uppercased() : name.capitalized, zone, match.lowerBound)
        }.sorted { $0.2 < $1.2 }
        var result: Widget?
        if let dateRange = text.range(of: #"\b[0-9]{4}-[0-9]{2}-[0-9]{2}\b"#, options: .regularExpression) {
            let date = String(text[dateRange])
            let past = contains("since", "elapsed")
            result = Widget(past ? "Days since \(date)" : "Countdown to \(date)",
                            "{\(past ? "since" : "days"):\(date)} days", [past ? "Since \(date)" : "Until \(date)", "{weekday}, {date}"], .hour)
        } else if let first = matches.first {
            let title = matches.prefix(2).map { "\($0.0) {\(field):\($0.1)}" }.joined(separator: "  ·  ")
            let rows = matches.prefix(8).map { "\($0.0)   {\(field):\($0.1)}" }
            result = Widget(matches.count == 1 ? "\(first.0) time" : "World clock", title,
                            rows + ["{weekday:\(first.1)}, {date:\(first.1)}", "Local time   {\(field)}"])
        } else if var widget = original, twelve || contains("24-hour", "24 hour") {
            let convert = { (input: String) in
                input.replacingOccurrences(of: #"\{time(12)?(?=[:}])"#, with: "{\(field)", options: .regularExpression)
            }
            widget.title = convert(widget.title)
            widget.menu = widget.menu.map(convert)
            if widget != original { result = widget }
        } else {
            let name: String?
            if contains("moon", "lunar") { name = "Moon phase" }
            else if contains("workday", "work day", "9 to 5") { name = "Workday" }
            else if contains("week number", "iso week", "week of", "what week") { name = "Week number" }
            else if contains("year") { name = "Year progress" }
            else if contains("day progress", "of the day", "my day", "today’s progress") { name = "Day progress" }
            else if contains("disk", "storage", "free space", "mac at a glance") { name = "Mac at a glance" }
            else if contains("battery", "plugged in") { name = "Battery" }
            else if contains("uptime", "startup", "last restart") { name = "Uptime" }
            else if contains("world clock", "time zone") { name = "World clock" }
            else if contains("local time", "clock", "what time is it", "today’s date", "today's date") {
                name = nil
                result = Widget("Local time", "{\(field)}", ["{weekday}, {date}", "Week {week}"])
            } else { name = nil }
            if let name { result = catalog.first { $0.name == name } }
        }
        guard var widget = result else {
            throw Problem("Built-in handles clocks, dates, progress, the moon and Mac stats. Choose a model in Settings for other requests.")
        }
        if contains("no label", "just the time", "only the time"), let first = matches.first {
            widget.title = "{\(field):\(first.1)}"
        }
        return try widget.validated()
    }
}
