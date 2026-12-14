import SwiftUI
import PipitCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let work: Workspace
    @State private var provider: Provider
    @State private var model: String
    @State private var key = ""
    @State private var choices = [Provider: ToolPaths]()
    @State private var verified: SubscriptionTool?
    @State private var saved = false
    @State private var keyRemoval = false
    @State private var localModels = [String]()
    @State private var localHint: String?
    @State private var problem: String?

    init(work: Workspace) {
        self.work = work
        let provider = work.pendingProvider ?? work.preferences.provider
        _provider = State(initialValue: provider)
        _model = State(initialValue: work.preferences.model(provider))
    }

    var body: some View {
        @Bindable var prefs = work.preferences
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.headline)
                Spacer()
            }.padding(.horizontal, 22).padding(.top, 18)
            Form {
                Section("Widget maker") {
                    Picker("Use", selection: $provider) {
                        ForEach(Provider.allCases) { Text($0.label).tag($0) }
                    }
                    if provider == .builtIn {
                        Text("Clocks, dates, progress, moon phases and Mac stats work offline.")
                            .foregroundStyle(.secondary)
                    } else if let tool = provider.tool {
                        let selection = provider
                        let paths = Binding(get: { choices[selection] ?? prefs.paths(selection) }, set: {
                            verified = nil
                            choices[selection] = $0
                        })
                        SubscriptionSettings(tool: tool, paths: paths, verified: $verified, model: $model)
                            .id(tool)
                    } else {
                        HStack {
                            TextField("Model", text: $model, prompt: Text(provider.defaultModel))
                            if provider == .ollama && !localModels.isEmpty {
                                Menu("Installed") {
                                    ForEach(localModels, id: \.self) { item in Button(item) { model = item } }
                                }.fixedSize()
                            }
                        }
                        if provider.needsKey {
                            HStack {
                                SecureField("API key", text: $key, prompt: Text(saved ? "Saved in Keychain" : "Paste a key"))
                                if saved {
                                    Button("Remove…", role: .destructive) { keyRemoval = true }
                                }
                            }
                            Text("Your description and any widget you revise go to \(provider == .claude ? "Anthropic" : "OpenAI"). Pipit saves your API key in Keychain.")
                                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(localHint ?? "Looking for models on this Mac…")
                                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Section("Menu bar") {
                    Picker("Add widgets to", selection: $prefs.host) {
                        ForEach(PluginHost.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if prefs.host == .swiftBar {
                        folder("Plugin folder", url: prefs.swiftBarFolder, shared: false)
                    }
                    if prefs.host.appURL == nil {
                        Link("Download \(prefs.host.rawValue) ↗", destination: prefs.host.site)
                    }
                }
                Section("Gallery") {
                    folder("Shared folder", url: prefs.sharedFolder, shared: true)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let problem {
                    Text(problem).foregroundStyle(.red).lineLimit(2).font(.callout)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { save() }.keyboardShortcut(.defaultAction)
                    .disabled(provider.tool != nil && verified != provider.tool)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 474, height: 514)
        .tint(Color.jade)
        .onDisappear { work.pendingProvider = nil }
        .task(id: provider) {
            key = ""
            problem = nil
            saved = false
            model = prefs.model(provider)
            if provider.needsKey {
                do { saved = try !Keyring.read(provider).isEmpty }
                catch { problem = error.localizedDescription }
            } else if provider == .ollama {
                localHint = nil
                do {
                    let items = try await Generator.localModels()
                    guard !Task.isCancelled else { return }
                    localModels = items
                    if let first = items.first, !items.contains(model), model == provider.defaultModel { model = first }
                    localHint = items.isEmpty ? "Download a model in Ollama first." : "Pipit connects to Ollama on this Mac."
                } catch {
                    if !Task.isCancelled { localHint = "Start Ollama on this Mac and enter the name of an installed model." }
                }
            }
        }
        .confirmationDialog("Remove the \(provider.rawValue) API key from Keychain?", isPresented: $keyRemoval, titleVisibility: .visible) {
            Button("Remove key", role: .destructive) {
                do { try Keyring.delete(provider); key = ""; saved = false }
                catch { problem = error.localizedDescription }
            }
        }
    }

    private func folder(_ label: String, url: URL?, shared: Bool) -> some View {
        LabeledContent(label) {
            if let url {
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(url.path)
            }
            Button("Choose…") { _ = work.preferences.chooseFolder(shared: shared) }
            if shared, url != nil {
                Button { work.preferences.sharedFolder = nil } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).help("Disconnect folder").accessibilityLabel("Disconnect folder")
            }
        }
    }

    private func save() {
        do {
            if provider.needsKey && !saved && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problem = "Enter an API key or choose Built-in."
                return
            }
            try work.preferences.save(provider: provider, model: model, key: key, paths: choices[provider] ?? work.preferences.paths(provider))
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
