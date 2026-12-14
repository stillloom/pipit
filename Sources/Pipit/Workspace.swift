import AppKit
import Observation
import PipitCore
import UniformTypeIdentifiers

@Observable @MainActor
final class Workspace {
    let preferences: Preferences
    let menuBar: MenuBar
    var nativeID: UUID?
    var scriptID: UUID?
    var pin: Pin? { menuBar.pin(nativeID) }
    var live: LiveWidget? {
        guard let pin, pin.widget == draft else { return nil }
        return menuBar.running[pin.id]
    }
    var externalHost: PluginHost? { nativeID == nil ? viewing?.host ?? preferences.externalHost : nil }
    let gallery = Files.builtins
    private(set) var shared = [Widget]()
    private(set) var installed = [Installation]()
    var prompt = ""
    var page: Page = .new
    var originalWish: String?
    var saved: [Widget] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(saved) { preferences.defaults.set(data, forKey: "widgets") }
        }
    }
    var history = [Widget]()
    var showHost = false
    var trying = false
    var lastRun: Date?
    var inspecting = true
    let trial = Trial()
    @ObservationIgnored var timer: Task<Void, Never>?
    var focusID = 0
    var draft: Widget?
    private var preview: Output?
    var output: Output? {
        if let live { return live.output }
        return preview
    }
    var viewing: Installation?
    var loading = false
    var generating = false
    var message: String?
    var problem: String?
    var pendingProvider: Provider?
    var showSettings = false
    var showScript = false
    var showEditor = false
    var showSource = false
    var confirmRemoval = false
    var confirmShare = false

    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var rendering: Task<Void, Never>?
    @ObservationIgnored private var scan: Task<Void, Never>?

    init(preferences: Preferences, menuBar: MenuBar) {
        self.preferences = preferences
        self.menuBar = menuBar
        if let bytes = preferences.defaults.data(forKey: "widgets"),
           let items = try? JSONDecoder().decode([Widget].self, from: bytes) {
            saved = items.compactMap { try? $0.validated() }
        }
    }

    var canMake: Bool { !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !generating }

    func closeWindow() {
        endTrial()
        timer?.cancel()
        rendering?.cancel()
        loading = false
        stop()
    }

    func reset() {
        stop()
        originalWish = nil
        history = []
        endTrial()
        timer?.cancel()
        lastRun = nil
        focusID += 1
        rendering?.cancel()
        draft = nil
        preview = nil
        nativeID = nil
        viewing = nil
        message = nil
        problem = nil
        prompt = ""
        loading = false
    }

    func stop() {
        generation?.cancel()
        generating = false
    }

    func make() {
        guard canMake else { return }
        let provider = preferences.provider
        let wish = prompt
        let current = draft
        message = nil
        problem = nil
        generating = true
        generation = Task {
            defer { if !Task.isCancelled { generating = false } }
            do {
                let key = try Keyring.read(provider)
                if provider.needsKey && key.isEmpty {
                    showSettings = true
                    return
                }
                let client = preferences.generator(for: provider, key: key)
                let result = try await client.make(wish, revising: current)
                try Task.checkCancellation()
                revise(result, wish: wish)
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func display(_ widget: Widget, installation: Installation? = nil, nativeID: UUID? = nil) {
        reset()
        draft = widget
        viewing = installation
        self.nativeID = nativeID
        if self.nativeID == nil && externalHost == nil {
            self.nativeID = menuBar.pins.first { $0.widget == widget }?.id
        }
        if live == nil && widget.source == nil { render() }
    }

    func render(allowNetwork: Bool = false) {
        guard let draft else { return }
        if let live { live.refresh(); return }
        rendering?.cancel()
        loading = true
        problem = nil
        timer?.cancel()
        rendering = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                let result = try await Plugin.preview(draft, allowNetwork: allowNetwork)
                try Task.checkCancellation()
                preview = result
                lastRun = Date()
                if trying { trial.show(result, url: draft.link) }
                timer = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(draft.interval.seconds)) }
                    catch { return }
                    self?.render(allowNetwork: allowNetwork)
                }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func refreshLibrary() {
        scan?.cancel()
        let locations = PluginHost.allCases.compactMap { host in preferences.folder(for: host).map { (host, $0) } }
        let sharedURL = preferences.sharedFolder
        scan = Task {
            let result = await Task.detached {
                var items = [Installation]()
                var seen = Set<URL>()
                var warning: String?
                for (host, folder) in locations where seen.insert(folder.resolvingSymlinksInPath()).inserted {
                    do { items += try Installation.list(in: folder, host: host) }
                    catch { warning = "Couldn’t read the \(host.rawValue) plugin folder." }
                }
                var incoming = [Widget]()
                if let sharedURL {
                    do { incoming = try Files.gallery(at: sharedURL) }
                    catch { warning = "The shared folder isn’t available. Check its location in Settings." }
                }
                return (items, incoming, warning)
            }.value
            guard !Task.isCancelled else { return }
            installed = result.0
            shared = result.1
            if let warning = result.2 { problem = warning }
        }
    }

    func openFile(_ url: URL) {
        guard url.isFileURL else { return }
        do { display(try Files.open(url)) }
        catch { problem = error.localizedDescription }
    }

    func pickFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pipit, .json]
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url { openFile(url) }
    }

    func export(plugin: Bool = false) {
        guard let draft else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = plugin ? [.shellScript] : [.pipit]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = plugin ? "pipit-\(draft.fileStem).\(draft.interval.rawValue).sh" : "\(draft.fileStem).pipit"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try plugin ? Plugin.script(draft) : draft.encoded(pretty: true)
            try data.write(to: url, options: .atomic)
            if plugin { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
            message = "Saved \(url.lastPathComponent)"
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    func install() {
        guard let draft else { return }
        guard let host = externalHost else {
            do {
                let item = Pin(.widget(draft), id: nativeID ?? UUID())
                try menuBar.save(item, preview: output)
                endTrial()
                timer?.cancel()
                rendering?.cancel()
                loading = false
                saved.removeAll { $0 == draft }
                nativeID = item.id
                preview = nil
                problem = nil
                message = nil
            } catch { problem = error.localizedDescription }
            return
        }
        if host.appURL == nil { showHost = true; return }
        if preferences.folder(for: host) == nil && !preferences.chooseFolder(shared: false) { return }
        guard let folder = preferences.folder(for: host) else { return }
        do {
            let item = try viewing?.update(to: draft) ?? Installation.install(draft, in: folder, host: host)
            keep(draft, replacing: viewing?.widget)
            viewing = item
            endTrial()
            problem = nil
            message = host == .xbar ? "Open xbar or choose Refresh All." : "Open SwiftBar to see your widget."
            refreshLibrary()
        } catch { problem = error.localizedDescription }
    }

    func remove() {
        guard let viewing else { return }
        do {
            try viewing.remove()
            keep(viewing.widget)
            self.viewing = nil
            message = "Moved \(viewing.widget.name) to the Trash."
            problem = nil
            refreshLibrary()
        } catch { problem = error.localizedDescription }
    }

    func share() {
        guard let draft else { return }
        if preferences.sharedFolder == nil && !preferences.chooseFolder(shared: true) { return }
        guard let folder = preferences.sharedFolder else { return }
        do {
            _ = try Files.share(draft, in: folder)
            problem = nil
            message = "Shared in \(folder.lastPathComponent)."
            refreshLibrary()
        } catch { problem = error.localizedDescription }
    }
}
