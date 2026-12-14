import AppKit
import PipitCore

enum Page: String, CaseIterable {
    case new = "New", library = "My Widgets", gallery = "Gallery"
}

extension Interval {
    var seconds: Int {
        switch self {
        case .seconds: 10
        case .minute: 60
        case .five: 300
        case .fifteen: 900
        case .thirty: 1800
        case .hour: 3600
        }
    }
}

@MainActor final class Trial: NSObject {
    private var item: NSStatusItem?
    var title: String? { item?.button?.title }
    private var link: URL?
    var refresh: (() -> Void)?
    var finish: (() -> Void)?

    func show(_ output: Output, url: String?) {
        if item == nil { item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength) }
        item?.button?.title = output.title
        let menu = NSMenu()
        link = url.flatMap(URL.init(string:))
        for (i, row) in output.rows.enumerated() {
            let last = i == output.rows.count - 1
            let isLink = link != nil && i == output.rows.count - 2
            if last && i > 0 { menu.addItem(.separator()) }
            let selector = last ? #selector(run) : isLink ? #selector(openLink) : nil
            menu.addItem(withTitle: row, action: selector, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "End Preview", action: #selector(end), keyEquivalent: "").target = self
        item?.menu = menu
    }

    func hide() {
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    @objc private func run() { refresh?() }
    @objc private func end() { finish?() }
    @objc private func openLink() { if let link { NSWorkspace.shared.open(link) } }
}

extension Workspace {
    func navigate(_ page: Page) {
        reset()
        self.page = page
    }

    func back() {
        if draft == nil && generating { stop() }
        else { reset() }
    }

    func toggleTrial() {
        guard let output else { return }
        if trying { endTrial(); return }
        trying = true
        trial.refresh = { [weak self] in self?.render(allowNetwork: true) }
        trial.finish = { [weak self] in self?.endTrial() }
        trial.show(output, url: draft?.link)
    }

    func endTrial() {
        trial.hide()
        trying = false
    }

    func keep(_ widget: Widget, replacing old: Widget? = nil) {
        var library = saved.filter { $0 != widget && $0 != old }
        library.insert(widget, at: 0)
        saved = library
    }

    func discard(_ widget: Widget) {
        saved.removeAll { $0 == widget }
        if draft == widget { reset() }
    }

    func revise(_ widget: Widget, wish: String? = nil) {
        let chain = history
        let previous = draft
        let oldWish = originalWish
        let wasSaved = previous.map { saved.contains($0) } ?? false
        let installed = viewing
        display(widget, installation: installed, nativeID: nativeID)
        originalWish = wish ?? oldWish
        if let previous { history = chain + [previous] }
        if (wasSaved || wish != nil) && installed == nil && nativeID == nil { keep(widget, replacing: previous) }
    }

    func setInterval(_ interval: Interval) {
        guard var widget = draft, widget.interval != interval else { return }
        widget.interval = interval
        do { try revise(widget.validated()) }
        catch { problem = error.localizedDescription }
    }

    func undoRevision() {
        guard let previous = history.popLast() else { return }
        let rest = history
        let quote = originalWish
        if let draft, saved.contains(draft) { keep(previous, replacing: draft) }
        display(previous, installation: viewing, nativeID: nativeID)
        originalWish = quote
        history = rest
    }

    func toggle(_ item: Widget, record: Installation?) {
        if let record {
            do {
                try record.remove()
                keep(record.widget)
                refreshLibrary()
            } catch { problem = error.localizedDescription }
        } else {
            // Feeds must be reviewed in the editor before running.
            if item.source != nil {
                display(item)
                return
            }
            guard let host = preferences.externalHost else {
                do {
                    try menuBar.save(Pin(.widget(item)))
                    saved.removeAll { $0 == item }
                } catch { problem = error.localizedDescription }
                return
            }
            if host.appURL == nil { display(item); return }
            if preferences.folder(for: host) == nil && !preferences.chooseFolder(shared: false) { return }
            guard let url = preferences.folder(for: host) else { return }
            do {
                _ = try Installation.install(item, in: url, host: host)
                refreshLibrary()
            } catch { problem = error.localizedDescription }
        }
    }

    func open(_ pin: Pin) {
        switch pin.content {
        case .widget(let widget): display(widget, nativeID: pin.id)
        case .script:
            scriptID = pin.id
            showScript = true
        }
    }

    func toggle(_ pin: Pin) {
        if pin.needsReview { open(pin); return }
        do {
            var changed = pin
            changed.enabled.toggle()
            try menuBar.save(changed)
        } catch { problem = error.localizedDescription }
    }
}
