import Foundation

/// Explicit code review path. Gallery definitions never use this type.
public struct CustomScript: Codable, Equatable, Sendable {
    public var name: String
    public var interval: Interval
    public var script: String

    public init(name: String = "", interval: Interval = .five, script: String = "") {
        self.name = name
        self.interval = interval
        self.script = script
    }

    public static func decode(_ data: Data) throws -> Self {
        guard let value = try? JSONDecoder().decode(Self.self, from: data) else {
            throw Problem("The model didn’t return a complete script. Try again.")
        }
        _ = try value.bytes()
        return value
    }

    public var filename: String {
        "custom-\(Widget(name, "", []).fileStem).\(interval.rawValue).sh"
    }

    public func bytes() throws -> Data {
        _ = try Widget(name, "Custom", []).validated()
        let hidden = CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\n\t"))
            .union(CharacterSet(charactersIn: "\u{202a}\u{202b}\u{202c}\u{202d}\u{202e}\u{2066}\u{2067}\u{2068}\u{2069}"))
        guard script.utf8.count < 196608, script.rangeOfCharacter(from: hidden) == nil else {
            throw Problem("Remove hidden control characters and keep the script under 192 KB.")
        }
        guard script.hasPrefix("#!/"), script.contains("\n"), !script.drop(while: { $0 != "\n" }).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Problem("Start with an interpreter line like #!/bin/zsh, then add your script.")
        }
        return Data(script.utf8)
    }

    public func installReviewed(in folder: URL) throws -> URL {
        let data = try bytes()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(filename)
        try Files.publish(data, to: url, executable: true)
        return url
    }

    static let instructions = """
    Write a complete readable macOS xbar and SwiftBar plugin. Return JSON only.
    Use the shape {"name":"Short name","interval":"5m","script":"#!/bin/zsh -f\\n..."}.
    Allowed intervals are 10s, 1m, 5m, 15m, 30m or 1h. Encode newlines in JSON.
    Prefer zsh with system tools and absolute paths. No third party packages.
    Print a compact title, then --- on its own line, then menu rows. Use -- for submenus.
    Support colors and href=https://... as appropriate. Add Refresh | refresh=true. Escape remote text before printing it.
    No pipes, control characters or newlines inside any value. Never evaluate remote data as code.
    Use HTTPS, small replies and short timeouts. Handle offline and error conditions honestly.
    Keep it read-only by default. Never modify settings, install software, collect credentials, embed secrets,
    access unrelated data or send personal data anywhere. Do not obfuscate. No Markdown or extra keys.
    """

    public static let example = CustomScript(name: "Office hours", interval: .minute, script: #"""
    #!/bin/zsh -f
    # Group offices by their local workday, Monday to Friday.
    typeset -a open_now closed
    office() {
        local city=$1 zone=$2 stamp day clock
        stamp=$(TZ="$zone" /bin/date '+%u %H:%M')
        day=${stamp%% *}
        clock=${stamp#* }
        if [[ $day -le 5 && "$clock" > 08:59 && "$clock" < 17:00 ]]; then
            open_now+=("$city   $clock")
        else
            closed+=("$city   $clock")
        fi
    }
    office London Europe/London
    office Tokyo Asia/Tokyo
    office Mumbai Asia/Kolkata
    office Brooklyn America/New_York
    print -r -- "$#open_now of 4 open"
    print -r -- '---'
    for row in "${open_now[@]}"; do print -r -- "$row"; done
    if (( $#closed )); then
        print -r -- 'After hours'
        for row in "${closed[@]}"; do print -r -- "--$row"; done
    fi
    print -r -- '---'
    print -r -- 'Refresh | refresh=true'
    """#)
}
