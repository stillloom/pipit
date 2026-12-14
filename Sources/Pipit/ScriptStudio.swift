import SwiftUI
import PipitCore
import UniformTypeIdentifiers

struct ScriptStudio: View {
    let work: Workspace
    @Environment(\.dismiss) var dismiss
    @State private var script = CustomScript()
    @State private var wish = ""
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?
    @State private var previous: CustomScript?
    @State private var settings = false
    @State private var installed: URL?
    @State private var saved: CustomScript?
    @State private var showingWidget = false
    @State private var discard = false

    init(work: Workspace) {
        self.work = work
        if let pin = work.menuBar.pin(work.scriptID), let stored = pin.script {
            _script = State(initialValue: stored)
            _saved = State(initialValue: stored)
            _showingWidget = State(initialValue: pin.enabled)
        } else {
            _wish = State(initialValue: work.prompt)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showingWidget, let live { widgetView(live) }
            else { editor }
        }
        .padding(20).frame(width: 668, height: 518)
        .tint(Color.jade)
        .interactiveDismissDisabled(unsaved)
        .onDisappear { task?.cancel() }
        .onChange(of: script) { installed = nil; errorText = nil }
        .sheet(isPresented: $settings) { SettingsView(work: work) }
        .confirmationDialog("Close without saving this script?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { dismiss() }
        }
    }

    private var pin: Pin? { work.menuBar.pin(work.scriptID) }
    private var live: LiveWidget? { work.scriptID.flatMap { work.menuBar.running[$0] } }
    private var externalHost: PluginHost? { work.scriptID == nil ? work.preferences.externalHost : nil }
    private var unsaved: Bool { !script.script.isEmpty && script != saved && script != pin?.script && installed == nil }
    private var action: String {
        if let host = externalHost { return "Add to \(host.rawValue)…" }
        return live == nil ? "Add to Menu Bar…" : "Update Widget…"
    }

    private func widgetView(_ live: LiveWidget) -> some View {
        VStack(spacing: 14) {
            HStack {
                Text(verbatim: live.pin.name).font(.headline).lineLimit(1)
                Spacer()
                Button("Edit Script") { showingWidget = false }
            }
            ZStack {
                if let menu = live.menu {
                    MenuPreview(menu: menu) { live.refresh() }
                } else if let problem = live.problem, !live.refreshing {
                    VStack(spacing: 10) {
                        Text("Couldn’t refresh \(live.pin.name)").font(.headline)
                        Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Try Again") { live.refresh() }
                    }.frame(maxWidth: 360)
                } else { WaitingBird() }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if live.refreshing { Text("Refreshing…") }
                else if live.menu != nil {
                    Label("In your menu bar · Refreshes every \(live.pin.interval.label)", systemImage: "checkmark")
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }.foregroundStyle(.secondary)
        }
    }

    private var editor: some View {
        let prefs = work.preferences
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Custom Script").font(.headline)
                Spacer()
                if let previous {
                    Button("Undo Draft") { script = previous; self.previous = nil }
                }
                if script.script.isEmpty {
                    Button("Office Hours Example") { script = .example }
                }
                if work.scriptID == nil { Button("Open…") { open() }.disabled(task != nil) }
            }
            HStack {
                TextField("Describe a script or a change…", text: $wish, axis: .vertical)
                    .font(.system(size: 15, design: .serif)).lineLimit(1...3).textFieldStyle(.plain)
                if prefs.provider == .builtIn {
                    Button("Choose Model…") { settings = true }.buttonStyle(.borderless)
                } else {
                    ModelMenu(work: work, openSettings: { settings = true }).disabled(task != nil)
                }
                if let task {
                    WaitingBird()
                    Button("Stop") { task.cancel(); self.task = nil }
                } else {
                    Button(script.script.isEmpty ? "Draft Script" : "Revise") { generate() }
                        .disabled(wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }.padding(10).background(Color.field, in: RoundedRectangle(cornerRadius: 9))
            if !script.script.isEmpty && prefs.provider != .builtIn {
                Text("Revise sends the full script to \(prefs.provider.label). Remove any secrets first.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                TextField("Script name", text: $script.name)
                Picker("Refresh", selection: $script.interval) {
                    ForEach(Interval.allCases, id: \.self) { Text("Every \($0.label)").tag($0) }
                }.fixedSize()
            }
            CodeEditor(text: $script.script).disabled(task != nil)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.rule, lineWidth: 0.5))
            if let errorText { Note(text: errorText) }
            else if let installed {
                Button("Show \(installed.lastPathComponent) in Finder") { NSWorkspace.shared.activateFileViewerSelecting([installed]) }
            } else if pin?.needsReview == true {
                Text("This script changed outside Pipit. Review it before running it again.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if live != nil {
                Text("Your changes won’t run until you approve them.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Review the code before you run it. Scripts can change files and send data over the network.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Close") {
                    if unsaved { discard = true } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save as Text…") { save() }.disabled(script.script.isEmpty)
                if live != nil && script == pin?.script {
                    Button("Show Widget") { showingWidget = true }.buttonStyle(.borderedProminent).disabled(task != nil)
                } else {
                    Button(action) { review() }
                        .buttonStyle(.borderedProminent).disabled(script.script.isEmpty || task != nil || installed != nil)
                }
            }
        }
    }

    private func generate() {
        let prefs = work.preferences
        let provider = prefs.provider
        guard provider != .builtIn else { settings = true; return }
        let before = script, input = wish
        errorText = nil
        task = Task {
            defer { if !Task.isCancelled { task = nil } }
            do {
                let key = try Keyring.read(provider)
                if provider.needsKey && key.isEmpty { settings = true; return }
                let client = prefs.generator(for: provider, key: key)
                let output = try await client.script(input, current: before.script)
                try Task.checkCancellation()
                guard script == before else { throw Problem("The script changed while the model was working. Try again.") }
                previous = before
                script = output
                if wish == input { wish = "" }
            } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
        }
    }

    private func review() {
        do {
            let value = script
            _ = try value.bytes()
            let prefs = work.preferences
            guard let host = externalHost else {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Run “\(value.name)” in Pipit?"
                alert.informativeText = "This script can read and change files and send data over the network. Only run code you trust.\n\nPipit will run it now, every \(value.interval.label) and when you reopen Pipit. Turn it off in My Widgets."
                alert.addButton(withTitle: "Cancel")
                alert.addButton(withTitle: live == nil ? "Run and Add" : "Run and Update").hasDestructiveAction = true
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                let item = Pin(.script(value), id: work.scriptID ?? UUID())
                try work.menuBar.save(item)
                work.scriptID = item.id
                saved = value
                previous = nil
                errorText = nil
                showingWidget = true
                return
            }
            if prefs.folder(for: host) == nil && !prefs.chooseFolder(shared: false) { return }
            guard let folder = prefs.folder(for: host) else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Run this script in \(host.rawValue)?"
            alert.informativeText = "\(host.rawValue) can run this script immediately and every \(value.interval.label). It can read or change your files and send data over the network. Only add code you’ve reviewed and trust.\n\n\(folder.appendingPathComponent(value.filename).path)"
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Add Script").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            installed = try value.installReviewed(in: folder)
            errorText = nil
        } catch { errorText = error.localizedDescription }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .shellScript, .script]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let opened = try CustomScript.open(url)
            previous = script
            script = opened
            saved = opened
        } catch { errorText = error.localizedDescription }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = script.filename + ".txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Data(script.script.utf8).write(to: url, options: .atomic)
                saved = script
            } catch { errorText = error.localizedDescription }
        }
    }
}

private struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 10, height: 10)
        view.delegate = context.coordinator
        view.string = text
        view.setAccessibilityLabel("Script")
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        view.isEditable = context.environment.isEnabled
        if view.string != text { view.string = text }
    }

    class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { text.wrappedValue = view.string }
        }
    }
}
