import CryptoKit
import Foundation

public struct Pin: Codable, Equatable, Identifiable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case widget(Widget)
        case script(CustomScript)
    }

    public let id: UUID
    public let content: Content
    public var enabled: Bool
    public fileprivate(set) var needsReview = false

    public init(_ content: Content, id: UUID = UUID(), enabled: Bool = true) {
        self.id = id
        self.content = content
        self.enabled = enabled
    }

    public var widget: Widget? { if case .widget(let value) = content { return value }; return nil }
    public var script: CustomScript? { if case .script(let value) = content { return value }; return nil }
    public var interval: Interval {
        switch content {
        case .widget(let widget): return widget.interval
        case .script(let script): return script.interval
        }
    }
    public var name: String {
        switch content {
        case .widget(let widget): return widget.name
        case .script(let script): return script.name
        }
    }

    fileprivate func checksum() throws -> Data {
        switch content {
        case .widget(let widget): _ = try widget.validated()
        case .script(let script): _ = try script.bytes()
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Data(SHA256.hash(data: try encoder.encode(self)))
    }
}

/// Only Pipit's saved copies can be restored. An imported file is never a live
/// reference. Changing the saved bytes outside Pipit requires a fresh review.
public struct PinStore {
    private let directory: URL
    private let defaults: UserDefaults
    private let key = "approvedPins"
    private var file: URL { directory.appendingPathComponent("MenuBar.json") }
    private let limit = 16 * 1024 * 1024

    public init(directory: URL, defaults: UserDefaults) {
        self.directory = directory
        self.defaults = defaults
    }

    public func load() throws -> [Pin] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let bytes = try Files.read(file, limit: limit)
        let pins = try JSONDecoder().decode([Pin].self, from: bytes)
        let approved = defaults.dictionary(forKey: key) as? [String: Data] ?? [:]
        var seen = Set<UUID>()
        return try pins.map { original in
            var pin = original
            guard seen.insert(pin.id).inserted else { throw Problem("Two widgets have the same ID.") }
            if try pin.checksum() != approved[pin.id.uuidString] || pin.needsReview {
                pin.enabled = false
                pin.needsReview = true
            }
            return pin
        }
    }

    public func save(_ pins: [Pin]) throws {
        var approved: [String: Data] = [:]
        for pin in pins {
            guard !pin.needsReview || !pin.enabled else { throw Problem("Review this widget before turning it on.") }
            if !pin.needsReview { approved[pin.id.uuidString] = try pin.checksum() }
        }
        let data = try JSONEncoder().encode(pins)
        guard data.count <= limit else { throw Problem("Remove a few widgets to make room for this one.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let temporary = directory.appendingPathComponent(".\(UUID().uuidString)")
        try data.write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        guard rename(temporary.path, file.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defaults.set(approved, forKey: key)
    }
}
