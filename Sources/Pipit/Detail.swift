import PipitCore
import SwiftUI

struct Detail: View {
    @Bindable var work: Workspace
    @Environment(\.colorScheme) private var scheme
    @State private var flip = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                ZStack {
                    if let output = work.output {
                        MenuPreview(output: output, link: work.draft?.link, refresh: { work.render(allowNetwork: true) })
                    } else if let widget = work.draft, !busy && !work.generating {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(work.live != nil ? "Couldn’t refresh" : widget.source == nil ? "Preview unavailable" : "Check the data source").font(.headline)
                            if let url = widget.source { Text(verbatim: url).textSelection(.enabled).foregroundStyle(.secondary) }
                            Button(widget.source == nil || work.live != nil ? "Try Again" : "Load Preview") { work.render(allowNetwork: true) }
                        }.padding(20).background(.background, in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: 320).padding(12)
                    } else {
                        WaitingBird().foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.colorScheme, flip ? (scheme == .dark ? .light : .dark) : scheme)
                HStack(spacing: 4) {
                    Button { flip.toggle() } label: { Image(systemName: "circle.lefthalf.filled").frame(width: 24, height: 24) }
                        .keyboardShortcut("a", modifiers: [.command, .shift]).help("Switch Preview Appearance")
                        .accessibilityLabel("Switch preview appearance")
                    Button { work.render(allowNetwork: true) } label: { Image(systemName: "arrow.clockwise").frame(width: 24, height: 24) }
                        .keyboardShortcut("r").help("Run Again").accessibilityLabel("Run again")
                        .disabled(work.draft == nil || busy)
                    Spacer()
                    if work.generating && work.output != nil { WaitingBird() }
                    status.font(.caption).foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(.trailing)
                }.buttonStyle(.borderless).frame(minHeight: 24)
                if let problem = work.problem ?? work.live?.problem { Note(text: problem).frame(maxWidth: .infinity, alignment: .leading) }
                if work.draft != nil {
                    HStack(spacing: 6) {
                        TextField("Describe a change", text: $work.prompt)
                            .font(.system(size: 15, design: .serif))
                            .focused($focused).textFieldStyle(.plain)
                            .onSubmit { work.make() }
                        ModelMenu(work: work)
                        Button { work.make() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 19)) }
                            .buttonStyle(.borderless).disabled(!work.canMake).accessibilityLabel("Make Change").help("Make Change")
                    }
                    .padding(.horizontal, 10).frame(height: 38).background(Color.field, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Color.jade : Color.rule, lineWidth: 1))
                    .background(Button("Describe a Change") { focused = true }.keyboardShortcut("l").hidden())
                }
            }.padding(16)
            if let widget = work.draft, work.inspecting {
                Divider()
                Inspector(work: work, widget: widget).frame(width: 270)
            }
        }
        .onChange(of: work.focusID, initial: true) { focused = work.draft != nil }
        .onChange(of: work.live?.pin.id) { old, current in
            if old != nil && current == nil && work.draft?.source == nil && !work.loading { work.render() }
        }
    }

    private var busy: Bool { work.loading || work.live?.refreshing == true }

    @ViewBuilder private var status: some View {
        if work.generating {
            Text(work.preferences.provider == .builtIn ? "Making widget…" : "Asking \(work.preferences.provider.label)…")
        } else if busy { Text("Running…") }
        else if work.trying { Text("Live in your menu bar while the editor is open.") }
        else if let message = work.message { Text(message) }
        else if let date = work.live?.updated ?? work.lastRun, work.problem == nil && work.live?.problem == nil {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                let age = Int(tick.date.timeIntervalSince(date)) / 60
                Text(age < 1 ? "Updated just now" : "Updated \(age) min ago")
            }
        }
    }
}

private struct Inspector: View {
    @Bindable var work: Workspace
    var widget: PipitCore.Widget

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(widget.name).lineLimit(2).fontWeight(.medium)
                    Spacer()
                    Button("Edit…") { work.showEditor = true }
                }
                if let wish = work.originalWish {
                    Text("“\(wish)”").font(.system(size: 13, design: .serif)).italic().foregroundStyle(.secondary).lineLimit(3)
                } else if work.gallery.contains(widget) { Text("Built in").font(.caption).foregroundStyle(.secondary) }
            }
            Section("Refresh") {
                Picker("Refresh", selection: Binding(get: { widget.interval }, set: work.setInterval)) {
                    ForEach(Interval.allCases.filter { widget.source == nil || $0.seconds >= 300 }, id: \.self) {
                        Text("Every \($0.label)").tag($0)
                    }
                }.labelsHidden()
                if let address = widget.source, let host = URL(string: address)?.host {
                    Text("About \(86400 / widget.interval.seconds) requests a day to \(host).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("What it does") {
                let text = ([widget.title] + widget.menu).joined()
                if ["{time","{date","{day","{week","{year","{month","{work","{phase","{illumination","{moon","{since"].contains(where: text.contains) {
                    receipt("clock", "Reads the clock")
                }
                if text.contains("{battery}") || text.contains("{power}") { receipt("battery.75percent", "Reads battery status") }
                if text.contains("{free}") { receipt("internaldrive", "Checks free disk space") }
                if text.contains("{uptime}") { receipt("laptopcomputer", "Reads system uptime") }
                if widget.source != nil { receipt("network", "Reads a public JSON feed") }
                if widget.link != nil { receipt("arrow.up.right", "Opens a link on click") }
                if widget.link != nil || widget.source != nil { Addresses(widget: widget) }
                Button("Show Script") { work.showSource = true }.buttonStyle(.plain).foregroundStyle(Color.jade)
            }
            if work.viewing == nil && work.nativeID == nil && !work.saved.contains(widget) {
                Button("Save to My Widgets") { work.keep(widget) }
            }
            if !work.history.isEmpty { Button("Undo Last Change") { work.undoRevision() } }
        }.formStyle(.grouped)
    }

    private func receipt(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(.secondary)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12))
    }
}
