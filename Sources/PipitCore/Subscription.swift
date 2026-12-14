import Foundation

public enum SubscriptionTool: String, Sendable {
    case codex, claude

    public var title: String { self == .codex ? "Codex" : "Claude Code" }
    public var account: String { self == .codex ? "ChatGPT" : "Claude" }
    public var homeVariable: String { self == .codex ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR" }
    public var setup: URL {
        URL(string: self == .codex ? "https://developers.openai.com/codex/cli/" : "https://code.claude.com/docs/en/setup")!
    }

    public func locate(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let fm = FileManager.default
        // Finder doesn't read a user's shell profile. Resolve common native and
        // npm installs without starting a login shell or running its startup code.
        var paths = [".local/bin", ".volta/bin", ".npm-global/bin", ".bun/bin", "Library/pnpm"]
            .map { home.appendingPathComponent($0) }
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        if let versions = try? fm.contentsOfDirectory(at: nvm, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            paths += versions.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
                .map { $0.appendingPathComponent("bin") }
        }
        paths += ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
        if self == .codex { paths.append(URL(fileURLWithPath: "/Applications/Codex.app/Contents/Resources")) }
        return paths.map { $0.appendingPathComponent(rawValue) }.first(where: Self.isExecutable)
    }

    static func isExecutable(_ url: URL) -> Bool {
        url.isFileURL && FileManager.default.isExecutableFile(atPath: url.path) &&
            (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
}

public struct Subscription: Sendable {
    public let tool: SubscriptionTool
    public let executable: URL?
    public let folder: URL?

    public init(_ tool: SubscriptionTool, executable: URL? = nil, folder: URL? = nil) {
        self.tool = tool
        self.executable = executable ?? tool.locate()
        self.folder = folder
    }

    func environment(_ parent: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        // Never forward API keys, OAuth tokens, provider overrides or an agent's
        // own session environment. The CLI manages its normal account storage.
        let allowed = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_CTYPE", "TZ"]
        var result = parent.filter { allowed.contains($0.key) }
        let bin = executable?.deletingLastPathComponent().path
        result["PATH"] = ([bin].compactMap { $0 } + ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin"]).joined(separator: ":")
        result["NO_COLOR"] = "1"
        if let folder { result[tool.homeVariable] = folder.path }
        return result
    }

    public var loginCommand: String {
        func quote(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let prefix = folder.map { "\(tool.homeVariable)=\(quote($0.path)) " } ?? ""
        let command = executable.map { quote($0.path) } ?? tool.rawValue
        return prefix + command + (tool == .codex ? " login" : " auth login")
    }

    public var installed: Bool { executable.map(SubscriptionTool.isExecutable) ?? false }

    private func resolved() throws -> URL {
        guard let executable, installed else {
            throw Problem("Install \(tool.title) or choose its location.")
        }
        if let folder, (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            throw Problem("The account folder is unavailable. Choose another folder or use the default.")
        }
        return executable
    }

    public func check() async throws {
        let command = try resolved()
        let args = tool == .codex ? ["login", "status"] : ["--safe-mode", "auth", "status", "--json"]
        let result = try await CLIProcess().run(executable: command, arguments: args, environment: environment(), timeout: 15)
        try validateLogin(result)
    }

    func validateLogin(_ result: CLIProcess.Result) throws {
        let signIn = Problem("Sign in with \(tool.account) in Terminal, then check again.")
        guard result.status == 0 else {
            if let failure = commandError(result) { throw failure }
            throw signIn
        }
        switch tool {
        case .codex:
            let lines = String(decoding: result.stdout + Data([10]) + result.stderr, as: UTF8.self)
                .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard lines.contains("logged in using chatgpt") else { throw signIn }
        case .claude:
            struct Auth: Decodable {
                let loggedIn: Bool
                let authMethod: String
                let apiProvider: String?
                let apiKeySource: String?
            }
            guard let auth = try? JSONDecoder().decode(Auth.self, from: result.stdout),
                  auth.loggedIn, auth.authMethod == "claude.ai",
                  auth.apiProvider == "firstParty", auth.apiKeySource == nil || auth.apiKeySource == "none" else {
                throw signIn
            }
        }
    }

    func arguments(model: String) throws -> [String] {
        var args: [String]
        switch tool {
        case .claude:
            args = ["--safe-mode", "--print", "--output-format", "json", "--no-session-persistence",
                    "--strict-mcp-config", "--tools", "", "--disable-slash-commands", "--permission-mode", "dontAsk"]
        case .codex:
            args = ["exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check", "--color", "never",
                    "--sandbox", "read-only", "-c", "forced_login_method=\"chatgpt\"", "-c", "web_search=\"disabled\""]
            for feature in ["shell_tool", "unified_exec", "apps", "memories", "plugins", "hooks", "multi_agent"] {
                args += ["-c", "features.\(feature)=false"]
            }
        }
        if !model.isEmpty {
            guard model.range(of: #"^[A-Za-z0-9][A-Za-z0-9._:+/-]{0,119}$"#, options: .regularExpression) != nil else {
                throw Problem("Enter a model name or leave the field blank for the default.")
            }
            args += ["--model", model]
        }
        if tool == .codex { args.append("-") }
        return args
    }

    func generate(instructions: String, prompt: String, model: String) async throws -> String {
        let args = try arguments(model: model)
        try await check()
        try Task.checkCancellation()
        let request = """
        Return the requested JSON only. Do not use tools, inspect files, run code, or change the environment.
        \(instructions)

        The following is the user's request and any existing widget data:
        \(prompt)
        """
        let result = try await CLIProcess().run(executable: resolved(), arguments: args,
                                                environment: environment(), input: request, timeout: 180)
        guard result.status == 0 else {
            throw commandError(result) ?? Problem("\(tool.title) couldn’t finish. Check your sign-in and model in Settings.")
        }
        if tool == .codex { return String(decoding: result.stdout, as: UTF8.self) }
        struct Reply: Decodable { let result: String; let is_error: Bool }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: result.stdout), !reply.is_error else {
            throw commandError(result) ?? Problem("Claude Code didn’t return an answer. Check your plan and model.")
        }
        return reply.result
    }

    private func commandError(_ result: CLIProcess.Result) -> Problem? {
        let text = String(decoding: result.stderr + result.stdout, as: UTF8.self).lowercased()
        if text.contains("unknown option") || text.contains("unexpected argument") || text.contains("unrecognized option") {
            return Problem("Update \(tool.title) to use it with Pipit.")
        }
        if text.contains("usage limit") || text.contains("rate limit") || text.contains("rate_limit") || text.contains("quota") {
            return Problem("\(tool.title) reached a usage limit. Try again later or choose another provider.")
        }
        if text.contains("not logged in") || text.contains("unauthorized") {
            return Problem("Sign in with \(tool.account) in Terminal, then check again.")
        }
        return nil
    }
}
