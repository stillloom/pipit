import SwiftUI
import PipitCore

@main
struct PipitApp: App {
    @State private var work: Workspace

    init() {
        var defaults = UserDefaults.standard
        #if DEBUG
        if CommandLine.arguments.contains("--screenshots") {
            defaults = UserDefaults(suiteName: "com.stillloom.pipit.Screenshots")!
            defaults.removePersistentDomain(forName: "com.stillloom.pipit.Screenshots")
        }
        #endif
        _work = State(initialValue: Workspace(preferences: Preferences(defaults: defaults)))
    }

    var body: some Scene {
        Window("Pipit", id: "main") {
            Studio(work: work)
                .modifier(WindowActions(work: work))
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
                    if let window = event.object as? NSWindow, window.title == "Pipit" { work.closeWindow() }
                }
                .onOpenURL { work.openFile($0) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    work.refreshLibrary()
                }
                .task {
                    #if DEBUG
                    if CommandLine.arguments.contains("--screenshots") {
                        await Snapshots.take(work)
                        return
                    }
                    #endif
                    work.refreshLibrary()
                }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 760, height: 505)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { work.showSettings = true }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Widget") { work.navigate(.new) }.keyboardShortcut("n")
                Button("Custom Script…") { work.showScript = true }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Open Widget…") { work.pickFile() }.keyboardShortcut("o")
                Divider()
                Button("Export Widget…") { work.export() }.keyboardShortcut("e").disabled(work.draft == nil)
                Button("Export Plugin…") { work.export(plugin: true) }.disabled(work.draft == nil)
            }
            CommandMenu("Widgets") {
                Button("New") { work.navigate(.new) }.keyboardShortcut("1")
                Button("My Widgets") { work.navigate(.library) }.keyboardShortcut("2")
                Button("Gallery") { work.navigate(.gallery) }.keyboardShortcut("3")
                Divider()
                Button("Undo Widget Change") { work.undoRevision() }.disabled(work.history.isEmpty)
                Button("Show Script") { work.showSource = true }.keyboardShortcut("s", modifiers: [.command, .option]).disabled(work.draft == nil)
            }
            CommandGroup(replacing: .help) {
                Link("Pipit Help", destination: URL(string: "https://github.com/stillloom/pipit#readme")!)
                Link("Widget Fields", destination: URL(string: "https://github.com/stillloom/pipit/blob/main/docs/widgets.md")!)
            }
        }
    }
}

struct WindowActions: ViewModifier {
    @Bindable var work: Workspace
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $work.showSettings, onDismiss: work.refreshLibrary) { SettingsView(work: work) }
            .sheet(isPresented: $work.showScript) { ScriptStudio(work: work) }
            .sheet(isPresented: $work.showHost) { GetHost(work: work) }
            .sheet(isPresented: $work.showEditor) {
                if let draft = work.draft { Editor(work: work, widget: draft) }
            }
            .sheet(isPresented: $work.showSource) {
                if let draft = work.draft { SourceView(widget: draft) }
            }
            .confirmationDialog("Move \(work.viewing?.widget.name ?? "this widget") to the Trash?", isPresented: $work.confirmRemoval, titleVisibility: .visible) {
                Button("Move to Trash", role: .destructive) { work.remove() }
            }
            .confirmationDialog("Share \(work.draft?.name ?? "this widget")?", isPresented: $work.confirmShare, titleVisibility: .visible) {
                Button("Share widget") { work.share() }
            } message: {
                Text("Anyone with access to the folder can read the widget, including its labels and web addresses.")
            }
    }
}

struct SourceView: View {
    @Environment(\.dismiss) private var dismiss
    let widget: PipitCore.Widget
    @State private var plugin = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("File", selection: $plugin) {
                    Text("Definition").tag(false)
                    Text("Script").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(16)
            Divider()
            ScrollView([.horizontal, .vertical]) {
                if let data = try? (plugin ? Plugin.script(widget) : widget.encoded(pretty: true)) {
                    Text(verbatim: String(decoding: data, as: UTF8.self))
                        .font(.system(size: 12, design: .monospaced))
                        .lineSpacing(3).textSelection(.enabled).padding(18)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .textBackgroundColor))
        }.frame(width: 620, height: 440)
    }
}
