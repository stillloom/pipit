import SwiftUI
import PipitCore

struct ToolPaths: Hashable {
    var executable: URL?
    var folder: URL?
    var node: URL?
}

struct SubscriptionSettings: View {
    let tool: SubscriptionTool
    @Binding var paths: ToolPaths
    @Binding var verified: SubscriptionTool?
    @Binding var codexModels: [ModelOption]
    @State private var advanced = false
    @State private var checking = true
    @State private var errorText: String?
    @State private var issue: SubscriptionIssue?
    @State private var detected: URL?
    @State private var runtime: URL?
    @State private var attempt = 0
    @State private var copied = false

    private struct Check: Equatable {
        let paths: ToolPaths
        let attempt: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if checking {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text("Checking \(tool.title)…").foregroundStyle(.secondary)
                }
            } else if let errorText {
                Note(text: errorText)
                HStack {
                    if detected == nil {
                        Link("Install \(tool.title) ↗", destination: tool.setup)
                    } else if issue == .needsNode(tool) {
                        Button("Choose Node.js…", action: chooseNode)
                    } else if issue == .signIn(tool) {
                        Button(copied ? "Copied" : "Copy Sign-In Command") {
                            let client = Subscription(tool, executable: detected, folder: paths.folder)
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(client.loginCommand, forType: .string)
                            copied = true
                        }.help("Paste the command in Terminal to sign in with \(tool.account).")
                    }
                    Spacer()
                    Button("Check Again") { attempt += 1 }
                }
            } else {
                Label("Signed in with \(tool.account)", systemImage: "checkmark.circle.fill")
                    .labelStyle(AccountLabel())
                Text("Requests count toward your plan’s usage limits.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)

        DisclosureGroup("Options", isExpanded: $advanced) {
            location("Command", url: detected, custom: paths.executable != nil) {
                let panel = NSOpenPanel()
                panel.message = "Choose the \(tool.rawValue) command. Pipit will run it to check your sign-in."
                panel.prompt = "Choose"
                panel.showsHiddenFiles = true
                panel.resolvesAliases = false
                if panel.runModal() == .OK, let url = panel.url {
                    paths = ToolPaths(executable: url, folder: paths.folder)
                }
            } reset: { paths = ToolPaths(folder: paths.folder) }
            if runtime != nil || paths.node != nil {
                location("Node.js", url: runtime, custom: paths.node != nil, choose: chooseNode) {
                    paths.node = nil
                }
            }
            location("Account folder", url: paths.folder, custom: paths.folder != nil) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.showsHiddenFiles = true
                panel.prompt = "Choose"
                panel.message = "Choose the folder you use for \(tool.homeVariable)."
                if panel.runModal() == .OK, let url = panel.url { paths.folder = url }
            } reset: { paths.folder = nil }
            Text("For a second account, choose its \(tool.homeVariable) folder.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .task(id: Check(paths: paths, attempt: attempt)) {
            verified = nil
            if tool == .codex { codexModels = [] }
            copied = false
            checking = true
            let client = Subscription(tool, executable: paths.executable, folder: paths.folder, node: paths.node)
            detected = client.installed ? client.executable : nil
            runtime = client.node
            issue = nil
            do {
                try await client.check()
                guard !Task.isCancelled else { return }
                errorText = nil
                verified = tool
            } catch {
                guard !Task.isCancelled else { return }
                errorText = error.localizedDescription
                issue = error as? SubscriptionIssue
            }
            checking = false
            if tool == .codex, verified == .codex, let models = try? await client.codexModels(),
               !Task.isCancelled { codexModels = models }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if errorText != nil && !checking { attempt += 1 }
        }
    }

    private func chooseNode() {
        let panel = NSOpenPanel()
        panel.message = "Run node -p 'process.execPath' in Terminal. Press ⇧⌘G here and paste the path."
        panel.prompt = "Choose Node.js"
        panel.showsHiddenFiles = true
        panel.resolvesAliases = false
        if panel.runModal() == .OK, let url = panel.url { paths.node = url }
    }

    private func location(_ title: String, url: URL?, custom: Bool, choose: @escaping () -> Void,
                          reset: @escaping () -> Void) -> some View {
        LabeledContent(title) {
            if let url {
                Text(url.path).lineLimit(1).truncationMode(.middle).help(url.path).font(.caption)
            } else { Text("Default").foregroundStyle(.secondary) }
            Button("Choose…", action: choose)
            if custom {
                Button(action: reset) { Image(systemName: "arrow.uturn.backward.circle") }
                    .buttonStyle(.borderless).accessibilityLabel("Reset \(title)").help("Use Default")
            }
        }
    }
}

private struct AccountLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(Color.jade)
            configuration.title
        }
    }
}
