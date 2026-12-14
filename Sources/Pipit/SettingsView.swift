import SwiftUI
import PipitCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let work: Workspace
    @State private var provider: Provider
    @State private var externalHost: PluginHost?
    @State private var drafts = [Provider: String]()
    @State private var key = ""
    @State private var choices = [Provider: ToolPaths]()
    @State private var verified: SubscriptionTool?
    @State private var saved = false
    @State private var keyRemoval = false
    @State private var localModels = [ModelOption]()
    @State private var codexModels = [ModelOption]()
    @State private var localHint: String?
    @State private var problem: String?

    init(work: Workspace) {
        self.work = work
        let provider = work.pendingProvider ?? work.preferences.provider
        _provider = State(initialValue: provider)
        _externalHost = State(initialValue: work.preferences.externalHost)
    }

    private func model(for provider: Provider) -> String {
        if let draft = drafts[provider] { return draft }
        let prefs = work.preferences
        if provider == .ollama && !prefs.hasSavedModel(provider) {
            return localModels.first(where: { $0.id == provider.defaultModel })?.id ?? localModels.first?.id ?? ""
        }
        return prefs.model(provider)
    }

    private var discovered: [ModelOption] {
        switch provider {
        case .codex: codexModels
        case .ollama: localModels
        default: []
        }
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
                    if provider != .builtIn {
                        let selected = provider
                        ModelPicker(options: selected.modelOptions(discovered: discovered, including: model(for: selected)),
                                    model: Binding(get: { model(for: selected) },
                                                   set: { drafts[selected] = $0 }))
                            .id(selected)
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
                        SubscriptionSettings(tool: tool, paths: paths, verified: $verified, codexModels: $codexModels)
                            .id(tool)
                    } else {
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
                    Picker("Run new widgets in", selection: $externalHost) {
                        Text("Pipit").tag(nil as PluginHost?)
                        ForEach(PluginHost.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    if let host = externalHost {
                        if host == .swiftBar { folder("Plugin folder", url: prefs.swiftBarFolder, shared: false) }
                        if host.appURL == nil { Link("Download \(host.rawValue) ↗", destination: host.site) }
                    } else {
                        Text("Widgets stay in the menu bar when you close the window. Quit Pipit to pause them.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                    .disabled((provider.tool != nil && verified != provider.tool) ||
                              (provider == .ollama && model(for: provider).isEmpty))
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
            if provider.needsKey {
                do { saved = try !Keyring.read(provider).isEmpty }
                catch { problem = error.localizedDescription }
            } else if provider == .ollama {
                localHint = nil
                do {
                    let items = try await Generator.localModels()
                    guard !Task.isCancelled else { return }
                    localModels = items.filter { !$0.isEmpty }.map { ModelOption($0) }
                    localHint = items.isEmpty ? "Download a model in Ollama first." : "Pipit connects to Ollama on this Mac."
                } catch {
                    if !Task.isCancelled { localHint = "Start Ollama on this Mac to see installed models." }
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
            try work.preferences.save(provider: provider, model: model(for: provider), key: key,
                                      paths: choices[provider] ?? work.preferences.paths(provider), discovered: discovered)
            work.preferences.externalHost = externalHost
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
