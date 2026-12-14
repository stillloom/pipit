import AppKit
import Observation
import PipitCore
import Security
import UniformTypeIdentifiers

enum Keyring {
    private static func query(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.stillloom.pipit.models",
         kSecAttrAccount as String: provider.rawValue]
    }

    static func read(_ provider: Provider) throws -> String {
        guard provider.needsKey else { return "" }
        var request = query(provider)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var output: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &output)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = output as? Data, let key = String(data: data, encoding: .utf8) else {
            throw Problem("Allow Pipit to read your \(provider.rawValue) key in Keychain.")
        }
        return key
    }

    static func save(_ key: String, for provider: Provider) throws {
        guard provider.needsKey else { return }
        let query = query(provider)
        let values = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var record = query.merging(values) { _, value in value }
            record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(record as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Keychain couldn’t save this API key.") }
    }

    static func delete(_ provider: Provider) throws {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Keychain couldn’t remove this API key.")
        }
    }
}

@MainActor @Observable
final class Preferences {
    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var host: PluginHost { didSet { defaults.set(host.rawValue, forKey: "host") } }
    var swiftBarFolder: URL? { didSet { defaults.set(swiftBarFolder?.path, forKey: "swiftBarFolder") } }
    var sharedFolder: URL? { didSet { defaults.set(sharedFolder?.path, forKey: "sharedFolder") } }
    private var models: [String: String] { didSet { defaults.set(models, forKey: "models") } }
    private var catalogs: [String: [ModelOption]] {
        didSet { defaults.set(try? JSONEncoder().encode(catalogs), forKey: "modelChoices") }
    }
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        provider = Provider(rawValue: defaults.string(forKey: "provider") ?? "") ?? .builtIn
        host = PluginHost(rawValue: defaults.string(forKey: "host") ?? "") ?? (PluginHost.swiftBar.appURL != nil ? .swiftBar : .xbar)
        models = defaults.dictionary(forKey: "models") as? [String: String] ?? [:]
        // Keep the prompt menu available without starting a CLI at launch.
        catalogs = defaults.data(forKey: "modelChoices").flatMap {
            try? JSONDecoder().decode([String: [ModelOption]].self, from: $0)
        } ?? [:]
        swiftBarFolder = defaults.string(forKey: "swiftBarFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        sharedFolder = defaults.string(forKey: "sharedFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func model(_ provider: Provider) -> String {
        models[provider.id] ?? provider.defaultModel
    }

    func hasSavedModel(_ provider: Provider) -> Bool { models[provider.id] != nil }

    func selectModel(_ id: String, for provider: Provider) {
        models[provider.id] = id
    }

    func options(for provider: Provider) -> [ModelOption] {
        provider.modelOptions(discovered: catalogs[provider.id] ?? [], including: model(provider))
    }

    func paths(_ provider: Provider) -> ToolPaths {
        let path = defaults.string(forKey: "executable." + provider.id)
        let folder = defaults.string(forKey: "accountFolder." + provider.id)
        let node = defaults.string(forKey: "node." + provider.id)
        return ToolPaths(executable: path.map { URL(fileURLWithPath: $0) },
                         folder: folder.map { URL(fileURLWithPath: $0, isDirectory: true) },
                         node: node.map { URL(fileURLWithPath: $0) })
    }

    func generator(for provider: Provider, key: String) -> Generator {
        let paths = paths(provider)
        return Generator(provider: provider, model: model(provider), key: key,
                         executable: paths.executable, folder: paths.folder, node: paths.node)
    }

    func save(provider: Provider, model: String, key: String, paths: ToolPaths, discovered: [ModelOption]) throws {
        if provider.tool != nil {
            defaults.set(paths.executable?.path, forKey: "executable." + provider.id)
            defaults.set(paths.folder?.path, forKey: "accountFolder." + provider.id)
            defaults.set(paths.node?.path, forKey: "node." + provider.id)
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { try Keyring.save(trimmed, for: provider) }
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        models[provider.id] = name.isEmpty ? provider.defaultModel : name
        catalogs[provider.id] = discovered.isEmpty ? nil : discovered
        self.provider = provider
    }

    func folder(for host: PluginHost) -> URL? { host == .xbar ? PluginHost.xbarFolder : swiftBarFolder }

    func chooseFolder(shared: Bool) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = shared
        panel.prompt = "Choose"
        panel.message = shared ? "Choose a synced folder for shared widgets." : "Choose the plugin folder you set in SwiftBar."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        if shared { sharedFolder = url }
        else { swiftBarFolder = url }
        return true
    }
}

extension PluginHost {
    var appURL: URL? {
        let fm = FileManager.default
        let paths = [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        if let match = paths.map({ $0.appendingPathComponent(rawValue + ".app") }).first(where: { fm.fileExists(atPath: $0.path) }) {
            return match
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: self == .xbar ? "com.xbarapp.app" : "com.ameba.SwiftBar")
    }
}

extension UTType {
    static let pipit = UTType(exportedAs: "com.stillloom.pipit.widget", conformingTo: .json)
}
