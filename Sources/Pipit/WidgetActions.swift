import SwiftUI
import PipitCore

struct WidgetMenu: View {
    @Bindable var work: Workspace

    var body: some View {
        Menu {
            Button("Edit Widget…") { work.showEditor = true }
            if work.live == nil {
                Button(work.trying ? "End Preview" : "Try in Menu Bar") { work.toggleTrial() }
                    .disabled(work.output == nil).keyboardShortcut("t")
            }
            Button("Show Script") { work.showSource = true }
            if let viewing = work.viewing {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([viewing.url]) }
            }
            Divider()
            Button("Export Widget…") { work.export() }
            Button("Export Plugin…") { work.export(plugin: true) }
            Button("Share to Folder…") { work.confirmShare = true }
            if work.viewing != nil {
                Divider()
                Button("Remove from Menu Bar…", role: .destructive) { work.confirmRemoval = true }
            }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Widget actions").help("Widget actions")
    }
}

struct InstallControl: View {
    @Bindable var work: Workspace
    let widget: PipitCore.Widget

    private var title: String {
        if let item = work.viewing { return "Update in \(item.host.rawValue)" }
        if let host = work.externalHost { return "Add to \(host.rawValue)" + (host.appURL == nil ? "…" : "") }
        if let pin = work.pin, pin.enabled { return "Update Widget" }
        return "Add to Menu Bar"
    }

    var body: some View {
        if let pin = work.pin, pin.enabled, pin.widget == widget {
            Menu("In Menu Bar") {
                Button("Refresh") { work.live?.refresh() }
                Button("Turn Off") { work.toggle(pin) }
            }.fixedSize()
        } else if let item = work.viewing, item.widget == widget {
            Menu("Added to \(item.host.rawValue)") {
                if let url = item.host.appURL { Button("Open \(item.host.rawValue)") { NSWorkspace.shared.open(url) } }
                Button("Show Script in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Button("Remove from Menu Bar…") { work.confirmRemoval = true }
            }.fixedSize()
        } else {
            Button(title) { work.install() }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                .disabled(work.generating || work.output == nil)
        }
    }
}

struct GetHost: View {
    let work: Workspace
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let host = work.externalHost ?? .xbar
            Text("\(host.rawValue) isn’t installed").font(.headline)
            Text("You can run this widget in Pipit or download \(host.rawValue).")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Download \(host.rawValue)") { NSWorkspace.shared.open(host.site); dismiss() }
                Spacer()
                Button("Use Pipit") {
                    work.preferences.externalHost = nil
                    work.viewing = nil
                    dismiss()
                    work.install()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 452)
    }
}

struct Addresses: View {
    let widget: PipitCore.Widget
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let source = widget.source { row("Feed", source) }
            if let link = widget.link { row("Link", link) }
        }
    }

    private func row(_ label: String, _ address: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(.secondary)
            Text(verbatim: address).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.font(.callout)
    }
}
