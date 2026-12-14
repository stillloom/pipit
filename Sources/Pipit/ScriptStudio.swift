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
    @State private var savedText = ""
    @State private var discard = false

    var body: some View {
        @Bindable var prefs = work.preferences
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Custom Script").font(.headline)
                Spacer()
                if let previous {
                    Button("Undo Draft") { script = previous; self.previous = nil }
                }
                if script.script.isEmpty {
                    Button("Office Hours Example") { script = .example }
                }
                Button("Open…") { open() }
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
            if let installed {
                Button("Show \(installed.lastPathComponent) in Finder") { NSWorkspace.shared.activateFileViewerSelecting([installed]) }
            } else {
                Text("Pipit never runs this code. Review it before adding it to your menu bar.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Close") {
                    if unsaved { discard = true } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save as Text…") { save() }.disabled(script.script.isEmpty)
                Picker("Add to", selection: $prefs.host) {
                    ForEach(PluginHost.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize()
                Button("Add to \(prefs.host.rawValue)…") { review() }
                    .buttonStyle(.borderedProminent).disabled(script.script.isEmpty || task != nil || installed != nil)
            }
        }.padding(20).frame(width: 668, height: 518)
        .tint(Color.jade)
        .interactiveDismissDisabled(unsaved)
        .onAppear { wish = work.prompt }
        .onDisappear { task?.cancel() }
        .onChange(of: script) { installed = nil; errorText = nil }
        .sheet(isPresented: $settings) { SettingsView(work: work) }
        .confirmationDialog("Close without saving this script?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard Script", role: .destructive) { dismiss() }
        }
    }

    var unsaved: Bool { !script.script.isEmpty && script.script != savedText && installed == nil }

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
            let host = prefs.host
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
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let bytes = try handle.read(upToCount: 196608), bytes.count < 196608,
                  let text = String(data: bytes, encoding: .utf8) else { throw Problem("Choose a UTF-8 script under 192 KB.") }
            previous = script
            let parts = url.lastPathComponent.split(separator: ".")
            script = CustomScript(name: String(parts.first ?? "Script").replacingOccurrences(of: "custom-", with: ""),
                                  interval: parts.count > 2 ? Interval(rawValue: String(parts[1])) ?? .five : .five, script: text)
            savedText = text
        } catch { errorText = error.localizedDescription }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = script.filename + ".txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Data(script.script.utf8).write(to: url, options: .atomic)
                savedText = script.script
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
