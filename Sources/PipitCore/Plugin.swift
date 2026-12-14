import Foundation

public struct Output: Equatable, Sendable {
    public var title: String
    public var rows: [String]
    public init(title: String, rows: [String]) {
        self.title = title
        self.rows = rows
    }
}

public enum Plugin {
    private static let preamble = """
    #!/bin/sh
    # Pipit widget. The data below contains no model credentials.
    exec /usr/bin/osascript -l JavaScript - <<'PIPIT_END'
    const pipitData = '
    """

    public static func script(_ widget: Widget) throws -> Data {
        guard let resource = PipitResources.bundle.url(forResource: "Renderer", withExtension: "js") else {
            throw Problem("Pipit’s renderer is missing. Rebuild the app.")
        }
        let engine = try String(contentsOf: resource, encoding: .utf8)
        let source = preamble + (try widget.encoded().base64EncodedString()) + "'\n" + engine + "\nPIPIT_END\n"
        return Data(source.utf8)
    }

    // Only recognize plugins that still match our own renderer, including the data.
    public static func read(at url: URL) throws -> Widget {
        let bytes = try Files.read(url, limit: 80_000)
        guard let text = String(data: bytes, encoding: .utf8), text.hasPrefix(preamble),
              let line = text.dropFirst(preamble.count).split(separator: "'", maxSplits: 1).first,
              let data = Data(base64Encoded: String(line)) else { throw Problem("This file isn’t a Pipit plugin.") }
        let widget = try Widget.read(data)
        guard try script(widget) == bytes else { throw Problem("This plugin has changed outside Pipit.") }
        return widget
    }

    public static func preview(_ widget: Widget, allowNetwork: Bool = false) async throws -> Output {
        guard widget.source == nil || allowNetwork else { throw Problem("Load a preview to check the data source.") }
        // Preview exactly the bytes installed. Never execute files in the gallery or plugin directory.
        let bytes = try script(widget)
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            let input = Pipe(), stdout = Pipe()
            process.standardInput = input
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: bytes)
            try input.fileHandleForWriting.close()
            let result = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let lines = String(decoding: result, as: UTF8.self).components(separatedBy: "\n").filter { !$0.isEmpty }
            guard process.terminationStatus == 0, lines.count >= 3, lines[1] == "---" else {
                throw Problem("Pipit couldn’t run the preview. Check that macOS scripting is available.")
            }
            if lines[2] == "Couldn’t read the web data." || lines[2] == "Couldn’t read this Mac." {
                throw Problem(lines[2])
            }
            let rows = lines.dropFirst(2).map { $0.components(separatedBy: " | ").first ?? "" }
            return Output(title: lines[0], rows: rows)
        }.value
    }
}

public enum Files {
    static func read(_ url: URL, limit: Int = 32_768) throws -> Data {
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, (attrs.fileSize ?? .max) <= limit else {
            throw Problem("Choose a small, local widget file.")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: limit + 1) ?? Data()
    }

    public static func open(_ url: URL) throws -> Widget { try Widget.read(read(url)) }

    public static var builtins: [Widget] {
        guard let dir = PipitResources.bundle.url(forResource: "Gallery", withExtension: nil) else { return [] }
        return (try? gallery(at: dir)) ?? []
    }

    public static func gallery(at folder: URL) throws -> [Widget] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            .filter { $0.pathExtension == "pipit" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .prefix(250).compactMap { try? open($0) }
    }

    public static func share(_ widget: Widget, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(widget.fileStem + ".pipit")
        try publish(widget.encoded(pretty: true), to: url, executable: false)
        return url
    }

    // A host can run new files immediately. Write and chmod a hidden temporary file
    // in the same directory, then publish it in one exclusive rename.
    static func publish(_ data: Data, to url: URL, executable: Bool) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".pipit-\(UUID().uuidString)")
        try data.write(to: tmp, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if executable { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmp.path) }
        if renamex_np(tmp.path, url.path, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST { throw Problem("A file with this name already exists. Choose another name.") }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

public enum PluginHost: String, CaseIterable, Identifiable, Sendable {
    case xbar, swiftBar = "SwiftBar"
    public var id: String { rawValue }
    public var site: URL {
        URL(string: self == .xbar ? "https://github.com/matryer/xbar/releases" : "https://github.com/swiftbar/SwiftBar/releases")!
    }
    public static var xbarFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/xbar/plugins", isDirectory: true)
    }
}

public struct Installation: Identifiable, Equatable, Sendable {
    public let widget: Widget
    public let url: URL
    public let host: PluginHost
    public var id: URL { url }

    public static func list(in folder: URL, host: PluginHost) throws -> [Installation] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            .filter { $0.lastPathComponent.hasPrefix("pipit-") && $0.pathExtension == "sh" }
            .compactMap { url in
                guard let widget = try? Plugin.read(at: url) else { return nil }
                return Installation(widget: widget, url: url.resolvingSymlinksInPath(), host: host)
            }.sorted { $0.widget.name.localizedStandardCompare($1.widget.name) == .orderedAscending }
    }

    public static func install(_ widget: Widget, in folder: URL, host: PluginHost) throws -> Installation {
        let data = try Plugin.script(widget)
        let filename = "pipit-\(widget.fileStem).\(widget.interval.rawValue).sh"
        let url = folder.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Files.publish(data, to: url, executable: true)
        return Installation(widget: widget, url: url.resolvingSymlinksInPath(), host: host)
    }

    public func remove() throws {
        guard try Plugin.read(at: url) == widget else { throw Problem("This plugin has changed. Reopen it before removing it.") }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    public func update(to next: Widget) throws -> Installation {
        let bytes = try Plugin.script(next)
        let directory = url.deletingLastPathComponent()
        let target = directory.appendingPathComponent("pipit-\(next.fileStem).\(next.interval.rawValue).sh")
        guard try Plugin.read(at: url) == widget else { throw Problem("This widget changed outside Pipit. Open it again to edit it.") }
        if target != url {
            let new = try Self.install(next, in: directory, host: host)
            do { try remove() }
            catch {
                if (try? Plugin.read(at: new.url)) == next { try? new.remove() }
                throw error
            }
            return new
        }
        let temp = directory.appendingPathComponent(".pipit-\(UUID().uuidString)")
        try Files.publish(bytes, to: temp, executable: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard try Plugin.read(at: url) == widget else { throw Problem("The plugin changed while you were editing it.") }
        guard rename(temp.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return Installation(widget: next, url: url, host: host)
    }
}

enum PipitResources {
    static let bundle: Bundle = {
        if let url = Bundle.main.url(forResource: "Pipit_PipitCore", withExtension: "bundle"),
           let resources = Bundle(url: url) { return resources }
        #if DEBUG
        return Bundle.module
        #else
        // Avoid embedding the build machine's SwiftPM fallback path in the application.
        let sibling = Bundle.main.bundleURL.appendingPathComponent("Pipit_PipitCore.bundle")
        return Bundle(url: sibling) ?? .main
        #endif
    }()
}
