import AppKit
import Observation
import PipitCore

/// Owned by the app, independent of any editor or window.
@MainActor @Observable final class MenuBar {
    private let store: PinStore
    private(set) var pins: [Pin] = []
    private(set) var running: [UUID: LiveWidget] = [:]
    private(set) var loadError: String?
    @ObservationIgnored var openPipit: (() -> Void)?

    init(store: PinStore) {
        self.store = store
        do { pins = try store.load() }
        catch { loadError = "Pipit couldn’t read your menu bar widgets. Your saved file is unchanged." }
    }

    func restore() {
        for pin in pins where pin.enabled && running[pin.id] == nil { start(pin) }
    }

    func stopAll() {
        for item in running.values { item.stop() }
        running.removeAll()
    }

    func pin(_ id: UUID?) -> Pin? { pins.first { $0.id == id } }

    func save(_ pin: Pin, preview: Output? = nil) throws {
        if let loadError { throw Problem(loadError) }
        var next = pins
        if let index = pins.firstIndex(where: { $0.id == pin.id }) { next[index] = pin }
        else { next.append(pin) }
        try store.save(next)
        pins = next
        running.removeValue(forKey: pin.id)?.stop()
        if pin.enabled { start(pin, preview: preview) }
    }

    func remove(_ id: UUID) throws {
        if let loadError { throw Problem(loadError) }
        let next = pins.filter { $0.id != id }
        try store.save(next)
        pins = next
        running.removeValue(forKey: id)?.stop()
    }

    private func start(_ pin: Pin, preview: Output? = nil) {
        let live = LiveWidget(pin: pin, open: { [weak self] in self?.openPipit?() }, turnOff: { [weak self] in
            guard let self, var current = self.pin(pin.id) else { return }
            current.enabled = false
            do { try self.save(current) }
            catch { NSAlert(error: error).runModal() }
        })
        running[pin.id] = live
        live.start(preview: preview)
    }
}

@MainActor @Observable final class LiveWidget: NSObject {
    let pin: Pin
    private let open: () -> Void
    private let turnOff: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    @ObservationIgnored private var job: Task<Void, Never>?
    private(set) var menu: WidgetMenuContent?
    private(set) var output: Output?
    private(set) var problem: String?
    private(set) var updated: Date?
    private(set) var refreshing = false
    var title: String? { item.button?.title }
    var statusMenu: NSMenu? { item.menu }

    init(pin: Pin, open: @escaping () -> Void, turnOff: @escaping () -> Void) {
        self.pin = pin
        self.open = open
        self.turnOff = turnOff
        super.init()
    }

    func start(preview: Output?) {
        if let preview, let widget = pin.widget {
            output = preview
            menu = WidgetMenuContent(output: preview, link: widget.link)
            updated = Date()
            display()
            schedule()
        } else {
            display()
            refresh()
        }
    }

    func stop() {
        job?.cancel()
        job = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    private func schedule() {
        job = Task { [weak self, interval = pin.interval] in
            do { try await Task.sleep(for: .seconds(interval.seconds)) } catch { return }
            self?.refresh()
        }
    }

    @objc func refresh() {
        guard !refreshing else { return }
        job?.cancel()
        refreshing = true
        job = Task {
            do {
                switch pin.content {
                case .script(let script):
                    let result = try await script.runReviewed()
                    try Task.checkCancellation()
                    menu = result
                case .widget(let widget):
                    let result = try await Plugin.preview(widget, allowNetwork: true)
                    try Task.checkCancellation()
                    output = result
                    menu = WidgetMenuContent(output: result, link: widget.link)
                }
                updated = Date()
                problem = nil
            } catch {
                guard !Task.isCancelled else { return }
                menu = nil
                output = nil
                problem = error.localizedDescription
            }
            refreshing = false
            display()
            schedule()
        }
    }

    private func display() {
        let title = menu?.title ?? "\(pin.name) \(problem == nil ? "…" : "⚠︎")"
        item.button?.toolTip = pin.name
        item.button?.attributedTitle = Self.styled(title, color: menu?.color)
        let popup = NSMenu()
        if let menu {
            populate(popup, rows: menu.rows)
        } else {
            popup.addItem(withTitle: problem ?? "Updating…", action: nil, keyEquivalent: "")
            popup.addItem(withTitle: "Refresh", action: #selector(refresh), keyEquivalent: "").target = self
        }
        popup.addItem(.separator())
        popup.addItem(withTitle: "Open Pipit", action: #selector(showApp), keyEquivalent: "").target = self
        popup.addItem(withTitle: "Turn Off", action: #selector(disable), keyEquivalent: "").target = self
        item.menu = popup
    }

    private func populate(_ menu: NSMenu, rows: [WidgetMenuContent.Row]) {
        for row in rows {
            if row.isSeparator { menu.addItem(.separator()); continue }
            let action = row.link != nil || row.refresh ? #selector(activate(_:)) : nil
            let entry = menu.addItem(withTitle: row.text, action: action, keyEquivalent: "")
            if row.color != nil { entry.attributedTitle = Self.styled(row.text, color: row.color) }
            entry.target = self
            entry.representedObject = row
            if !row.children.isEmpty {
                let nested = NSMenu()
                populate(nested, rows: row.children)
                entry.submenu = nested
            }
        }
    }

    private static func styled(_ text: String, color: String?) -> NSAttributedString {
        guard let shade = color.flatMap(NSColor.widgetColor) else { return NSAttributedString(string: text) }
        return NSAttributedString(string: text, attributes: [.foregroundColor: shade])
    }

    @objc private func activate(_ sender: NSMenuItem) {
        guard let row = sender.representedObject as? WidgetMenuContent.Row else { return }
        if let link = row.link { NSWorkspace.shared.open(link) }
        if row.refresh { refresh() }
    }

    @objc private func showApp() { open() }
    @objc private func disable() { turnOff() }
}

extension NSColor {
    static func widgetColor(_ name: String) -> NSColor? {
        switch name {
        case "red": return .systemRed
        case "orange": return .systemOrange
        case "yellow": return .systemYellow
        case "green": return .systemGreen
        case "mint": return .systemMint
        case "teal": return .systemTeal
        case "cyan": return .systemCyan
        case "blue": return .systemBlue
        case "indigo": return .systemIndigo
        case "purple": return .systemPurple
        case "pink": return .systemPink
        case "brown": return .systemBrown
        case "gray", "grey": return .secondaryLabelColor
        case "black": return .black
        case "white": return .white
        default:
            guard name.hasPrefix("#"), name.count == 7, let rgb = UInt32(name.dropFirst(), radix: 16) else { return nil }
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }
}
