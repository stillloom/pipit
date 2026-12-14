import SwiftUI
import PipitCore

struct Tile: View {
    let widget: PipitCore.Widget
    var compact = false
    var shared = false
    let select: () -> Void
    @State private var hover = false
    @State private var reading: String?
    @Environment(\.colorScheme) var scheme

    var body: some View {
        Button(action: select) {
            if compact {
                VStack(alignment: .leading, spacing: 6) {
                    Chip(text: reading ?? "…")
                    Text(widget.name).lineLimit(1).font(.system(size: 12)).foregroundStyle(.secondary)
                }.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: reading ?? widget.source.flatMap { URL(string: $0)?.host } ?? "…")
                        .font(Font(NSFont.menuBarFont(ofSize: 0))).monospacedDigit().lineLimit(1)
                        .foregroundStyle(scheme.ink).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .trailing).background(scheme.sky)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(widget.name).font(.headline).lineLimit(1)
                        Text(summary).font(.system(size: 12)).lineLimit(2).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text("Every \(widget.interval.label)").font(.caption).foregroundStyle(.secondary)
                    }.padding(12)
                }.frame(height: 130).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }.buttonStyle(PaperButton(hover: hover)).onHover { hover = $0 }
            .task(id: widget) {
                guard widget.source == nil else { return }
                while !Task.isCancelled {
                    reading = (try? await Plugin.preview(widget))?.title ?? "Unavailable"
                    do { try await Task.sleep(for: .seconds(widget.interval.seconds)) }
                    catch { return }
                }
            }
    }

    var summary: String {
        if shared { return widget.source == nil ? "Uses local data." : "Reads a web feed." }
        switch widget.name {
        case "Tokyo time": return "Tokyo’s date and time alongside yours."
        case "World clock": return "London, New York, Mumbai and Tokyo."
        case "Moon phase": return "Tonight’s phase and illumination."
        case "Year progress": return "How much of the year has passed."
        case "Mac at a glance": return "Free space, battery and uptime."
        case "Week number": return "The ISO week and day of the year."
        case "Workday": return "Progress from nine to five."
        case "Battery": return "Charge level and power source."
        case "Day progress": return "Time elapsed since midnight."
        case "Uptime": return "Time since your Mac started up."
        default: return "Every \(widget.interval.label)"
        }
    }
}

struct Gallery: View {
    let work: Workspace
    let query: String
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let problem = work.problem { Note(text: problem) }
                let builtins = filtered(work.gallery)
                let shared = filtered(work.shared)
                if builtins.isEmpty && shared.isEmpty {
                    Text("Nothing in the gallery matches “\(query)”.").foregroundStyle(.secondary)
                }
                grid(builtins, shared: false)
                grid(shared, shared: true)
                HStack(spacing: 5) {
                    Text("The gallery lives on GitHub.").foregroundStyle(.secondary)
                    Link("Contribute a Widget", destination: URL(string: "https://github.com/stillloom/pipit/blob/main/CONTRIBUTING.md")!)
                }.font(.callout).frame(maxWidth: .infinity).padding(.top, 8)
            }.padding(24)
        }
    }

    func filtered(_ items: [PipitCore.Widget]) -> [PipitCore.Widget] {
        items.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder private func grid(_ items: [PipitCore.Widget], shared: Bool) -> some View {
        if !items.isEmpty {
            Text(shared ? "Shared with you" : "Built in").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 208), spacing: 12)], spacing: 12) {
                ForEach(items.indices, id: \.self) { i in
                    Tile(widget: items[i], shared: shared) { work.display(items[i]) }
                }
            }
        }
    }
}

struct Library: View {
    let work: Workspace
    let query: String

    var body: some View {
        let native = work.menuBar.pins.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let running = native.filter(\.enabled)
        let paused = native.filter { !$0.enabled }
        let active = work.installed.filter { matches($0.widget) }
        let off = work.saved.filter { widget in
            matches(widget) && !work.installed.contains(where: { $0.widget == widget }) && !native.contains(where: { $0.widget == widget })
        }
        VStack {
            if let problem = work.menuBar.loadError ?? work.problem { Note(text: problem).padding(12) }
            if active.isEmpty && off.isEmpty && native.isEmpty {
                VStack(spacing: 12) {
                    PipitMark().frame(width: 48, height: 48).foregroundStyle(.secondary)
                    if !query.isEmpty { Text("No widgets match “\(query)”.") }
                    else {
                        Text("No widgets yet").font(.headline)
                        Text("Make one from a wish, or take one from the gallery.").foregroundStyle(.secondary)
                        HStack {
                            Button("New Widget") { work.navigate(.new) }.buttonStyle(.borderedProminent)
                            Button("Open Gallery") { work.navigate(.gallery) }
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !active.isEmpty || !running.isEmpty {
                        Section("In the menu bar") {
                            ForEach(running) { pin in PinRow(work: work, pin: pin) }
                            ForEach(active) { record in
                                LibraryRow(work: work, widget: record.widget, record: record)
                            }
                        }
                    }
                    if !off.isEmpty || !paused.isEmpty {
                        Section("Off") {
                            ForEach(paused) { pin in PinRow(work: work, pin: pin) }
                            ForEach(off.indices, id: \.self) { index in
                                LibraryRow(work: work, widget: off[index], record: nil)
                            }
                        }
                    }
                }.listStyle(.inset)
            }
        }
    }

    private func matches(_ widget: PipitCore.Widget) -> Bool { query.isEmpty || widget.name.localizedCaseInsensitiveContains(query) }
}

private struct PinRow: View {
    let work: Workspace
    let pin: Pin
    @State private var confirm = false

    var body: some View {
        let live = work.menuBar.running[pin.id]
        HStack(spacing: 12) {
            Button { work.open(pin) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: pin.name).fontWeight(.medium).lineLimit(1)
                        Text("Every \(pin.interval.label)" + (pin.script == nil ? "" : " · Custom script"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let title = live?.menu?.title { Chip(text: title).frame(maxWidth: 220, alignment: .trailing) }
                    else if live?.problem != nil { Text("Couldn’t refresh").foregroundStyle(.secondary) }
                }.frame(height: 52).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if pin.needsReview {
                Button("Review") { work.open(pin) }.help("This widget changed outside Pipit.")
            } else {
                Toggle("Show in Menu Bar", isOn: Binding(get: { pin.enabled }, set: { _ in work.toggle(pin) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini).accessibilityLabel("\(pin.name) in menu bar")
            }
        }
        .contextMenu {
            Button("Open") { work.open(pin) }
            if let live { Button("Refresh") { live.refresh() } }
            Button("Delete…", role: .destructive) { confirm = true }
        }
        .confirmationDialog("Delete \(pin.name) from My Widgets?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do { try work.menuBar.remove(pin.id) }
                catch { work.problem = error.localizedDescription }
            }
        }
    }
}

private struct LibraryRow: View {
    let work: Workspace
    let widget: PipitCore.Widget
    let record: Installation?
    @State private var reading: String?
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 12) {
            Button { work.display(widget, installation: record) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(widget.name).fontWeight(.medium)
                        Text("Every \(widget.interval.label)" + (record.map { " · \($0.host.rawValue)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let reading { Chip(text: reading).frame(maxWidth: 180, alignment: .trailing).opacity(record == nil ? 0.6 : 1) }
                }.frame(height: 52).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if widget.source != nil && record == nil {
                Button("Review") { work.display(widget) }
            } else {
                Toggle("Show in Menu Bar", isOn: Binding(get: { record != nil }, set: { _ in work.toggle(widget, record: record) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini).accessibilityLabel("\(widget.name) in menu bar")
            }
        }
        .contextMenu {
            Button("Open") { work.display(widget, installation: record) }
            if let record {
                Button("Show Script in Finder") { NSWorkspace.shared.activateFileViewerSelecting([record.url]) }
            } else {
                Button("Delete…", role: .destructive) { confirm = true }
            }
        }
        .confirmationDialog("Delete \(widget.name) from My Widgets?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { work.discard(widget) }
        }
        .task(id: widget) {
            reading = nil
            if widget.source == nil { reading = try? await Plugin.preview(widget).title }
        }
    }
}
