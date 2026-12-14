import Foundation

/// The npm launcher and its interpreter can live in different installations.
/// Finder doesn't source shell profiles. Locate just Node without importing a
/// shell environment, running hooks or scanning the user's whole home directory.
enum NodeRuntime {
    static func isLauncher(_ executable: URL) -> Bool {
        guard SubscriptionTool.isExecutable(executable),
              let file = try? FileHandle(forReadingFrom: executable) else { return false }
        defer { try? file.close() }
        guard let prefix = try? file.read(upToCount: 128) else { return false }
        let line = String(decoding: prefix.prefix { $0 != 10 }, as: UTF8.self)
        return line.split(whereSeparator: \.isWhitespace).prefix(2) == ["#!/usr/bin/env", "node"]
    }

    static func versionBins(_ directory: URL, suffix: String = "bin", prefix: String = "") -> [URL] {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return entries.filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
            .map { $0.appendingPathComponent(suffix) }
    }

    static func locate(beside command: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       prefixes: [String] = ["/opt/homebrew", "/usr/local"]) -> URL? {
        func first(in bins: [URL]) -> URL? {
            bins.lazy.map { $0.appendingPathComponent("node") }
                .first { !$0.path.contains(":") && SubscriptionTool.isExecutable($0) }
        }
        let installations = prefixes.map { URL(fileURLWithPath: $0) }
        let bins = [command.deletingLastPathComponent()] + installations.map { $0.appendingPathComponent("bin") }
        if let node = first(in: bins) { return node }

        let local = [".local/bin", ".volta/bin", ".n/bin", ".nvm/current/bin", ".npm-global/bin",
                     "Library/pnpm", ".local/share/pnpm", ".bun/bin"]
        if let node = first(in: local.map { home.appendingPathComponent($0) }) { return node }
        for path in [".nvm/versions/node", ".local/share/mise/installs/node", ".asdf/installs/nodejs",
                     ".nodenv/versions", ".volta/tools/image/node", ".local/share/nvm",
                     "Library/pnpm/nodejs", ".local/share/pnpm/nodejs"] {
            if let node = first(in: versionBins(home.appendingPathComponent(path))) { return node }
        }
        for path in ["Library/Application Support/fnm", ".local/share/fnm", ".fnm"] {
            let versions = home.appendingPathComponent(path).appendingPathComponent("node-versions")
            if let node = first(in: versionBins(versions, suffix: "installation/bin")) { return node }
        }
        for installation in installations {
            if let node = first(in: versionBins(installation.appendingPathComponent("opt"), prefix: "node@")) {
                return node
            }
        }
        return nil
    }
}
