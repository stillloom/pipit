import SwiftUI
import PipitCore

struct Studio: View {
    @Bindable var work: Workspace
    @State private var filter = ""
    @State private var dropping = false
    private var editing: Bool { work.draft != nil || work.generating }

    var body: some View {
        Group {
            if editing { Detail(work: work) }
            else {
                switch work.page {
                case .new: NewWidget(work: work)
                case .library: Library(work: work, query: filter)
                case .gallery: Gallery(work: work, query: filter)
                }
            }
        }
        .frame(minWidth: 680, maxWidth: .infinity, minHeight: 444, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.jade)
        .toolbar {
            if editing {
                ToolbarItem(placement: .navigation) {
                    Button { work.back() } label: { Image(systemName: "chevron.left") }
                        .help("Back").accessibilityLabel("Back").keyboardShortcut("[")
                }
                ToolbarItem(placement: .principal) {
                    Text(work.draft?.name ?? "New Widget").font(.headline).lineLimit(1).truncationMode(.tail)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if work.generating {
                        Button("Stop") { work.stop() }.keyboardShortcut(.cancelAction)
                    } else if let draft = work.draft {
                        Button(work.trying ? "End Preview" : "Try in Menu Bar") { work.toggleTrial() }
                            .disabled(work.output == nil).keyboardShortcut("t")
                        InstallControl(work: work, widget: draft)
                        WidgetMenu(work: work)
                        Button { work.inspecting.toggle() } label: { Image(systemName: "sidebar.right") }
                            .help("Show Inspector").accessibilityLabel("Show Inspector")
                            .keyboardShortcut("i", modifiers: [.command,.option])
                    }
                }
            } else {
                ToolbarItem(placement: .principal) {
                    Picker("View", selection: $work.page) {
                        ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if work.page != .new {
                        TextField(work.page == .gallery ? "Search the gallery" : "Search", text: $filter)
                            .textFieldStyle(.roundedBorder).frame(width: 145)
                        Button { work.pickFile() } label: { Image(systemName: "square.and.arrow.down") }
                            .help("Import a Widget").accessibilityLabel("Import a Widget")
                    }
                    Button { work.showSettings = true } label: { Image(systemName: "gearshape") }
                        .help("Settings").accessibilityLabel("Settings")
                }
            }
        }
        .onChange(of: work.page) { _, _ in filter = ""; work.problem = nil }
        .onDisappear { work.closeWindow() }
        .dropDestination(for: URL.self) { urls, _ in
            guard let first = urls.first, first.isFileURL else { return false }
            work.openFile(first)
            return true
        } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.jade, lineWidth: 2).padding(8)
                    .overlay(Text("Drop to Import").padding().background(.regularMaterial, in: Capsule()))
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct NewWidget: View {
    @Bindable var work: Workspace
    @State private var help = false
    @FocusState private var focused: Bool
    var body: some View {
        ViewThatFits(in: .vertical) {
            column
            ScrollView { column.padding(.vertical, 18).frame(maxWidth: .infinity) }
        }
        .onAppear { focused = true }
        .onChange(of: work.focusID) { focused = true }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Wish", text: $work.prompt, prompt: Text("I wish my menu bar showed…").foregroundColor(.secondary), axis: .vertical)
                    .font(.system(size: 20, design: .serif))
                    .lineLimit(2...5).textFieldStyle(.plain)
                    .padding(16).focused($focused)
                    .onKeyPress(keys: [.return], phases: .down) { key in
                        guard !key.modifiers.contains(.shift) else { return .ignored }
                        work.make()
                        return .handled
                    }
                HStack {
                    ModelMenu(work: work)
                    Spacer()
                    Button("Make") { work.make() }
                        .disabled(!work.canMake).buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command).help("Make Widget (↩)")
                }.frame(height: 36).padding(.horizontal, 10).padding(.bottom, 5)
            }
            .background(Color.field, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Color.jade : Color.rule, lineWidth: 1))
            .background(RoundedRectangle(cornerRadius: 15).fill(Color.jade.opacity(focused ? 0.20 : 0)).padding(-3))
            if let problem = work.problem {
                Note(text: problem).padding(.top, 10)
            }
            HStack {
                Button("What can I wish for?") { help = true }
                    .foregroundStyle(Color.jade).popover(isPresented: $help) { Capabilities() }
                Spacer()
                Button("Custom Script…") { work.showScript = true }.foregroundStyle(.secondary)
            }.buttonStyle(.plain).font(.system(size: 12)).padding(.top, 10)
            Text("Try a widget").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary).padding(.top, 28).padding(.bottom, 8)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(work.gallery.filter { $0.name != "World clock" && $0.name != "Workday" }.prefix(6), id: \.name) { widget in
                    Tile(widget: widget, compact: true) { work.display(widget) }
                }
            }
        }.frame(width: 520).padding(.bottom, 24)
    }
}

struct ModelMenu: View {
    @Bindable var work: Workspace
    var openSettings: (() -> Void)?

    private func settings(_ provider: Provider? = nil) {
        work.pendingProvider = provider
        if let openSettings { openSettings() }
        else { work.showSettings = true }
    }

    private var providers: some View {
        ForEach(Provider.allCases) { provider in
            Button {
                work.problem = nil
                if provider == .builtIn { work.preferences.provider = provider }
                else { settings(provider) }
            } label: {
                if work.preferences.provider == provider { Label(provider.label, systemImage: "checkmark") }
                else { Text(provider.label) }
            }
        }
    }

    var body: some View {
        let prefs = work.preferences
        let provider = prefs.provider
        let options = prefs.options(for: provider)
        let selected = prefs.model(provider)
        let title = options.first { $0.id == selected }?.title ?? selected
        let label = selected.isEmpty ? provider.label : "\(provider.label) · \(title)"
        Menu {
            if provider == .builtIn {
                providers
                Divider()
            } else {
                Picker("Model", selection: Binding(get: { prefs.model(provider) }, set: {
                    prefs.selectModel($0, for: provider)
                    work.problem = nil
                })) {
                    ForEach(options) { option in Text(verbatim: option.title).tag(option.id) }
                }.pickerStyle(.inline)
                Divider()
                Menu("Switch Provider") { providers }
            }
            Button("Model Settings…") { settings() }
        } label: {
            Text(verbatim: label).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                .truncationMode(.tail)
        }.menuStyle(.borderlessButton).frame(maxWidth: 194).fixedSize().padding(.leading, 5)
            .disabled(work.generating)
            .help("Choose a Model")
    }
}

private struct Capabilities: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What widgets can show").font(.headline)
            Text("Built-in").fontWeight(.medium)
            Text("Clocks, countdowns, dates, progress, moon phases, battery, disk space and uptime.")
            Text("With a model").fontWeight(.medium)
            Text("Combine fields, add links or read a public JSON feed for weather, prices or other updates.")
            Text("For other data sources, submenus or custom actions, choose Custom Script.").foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(16).frame(width: 300)
    }
}
