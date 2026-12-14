import XCTest
@testable import PipitCore

final class SubscriptionTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Pipit CLI \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testSubscriptionChoicesAreSeparateFromAPIAccounts() {
        for provider in [Provider.codex, .claudeCode] {
            XCTAssertNotNil(provider.tool)
            XCTAssertFalse(provider.needsKey)
            XCTAssertNil(provider.endpoint)
            XCTAssertEqual(provider.defaultModel, "")
            XCTAssertThrowsError(try Generator(provider: provider, key: "fixture").request(for: "clock"))
        }
        XCTAssertEqual(Provider(rawValue: "Claude"), .claude)
        XCTAssertEqual(Provider(rawValue: "OpenAI"), .openAI)
        XCTAssertTrue(Provider.claude.needsKey)
        XCTAssertTrue(Provider.openAI.needsKey)
    }

    private func stub(_ source: String) throws -> URL {
        let executable = folder.appendingPathComponent("mock cli")
        try Data(("#!/bin/sh\nset -eu\n" + source + "\n").utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return executable
    }

    func testSignInRequiresTheRightAccount() throws {
        let claude = Subscription(.claude)
        let codex = Subscription(.codex)
        func reply(_ stdout: String = "", _ stderr: String = "", status: Int32 = 0) -> CLIProcess.Result {
            CLIProcess.Result(status: status, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
        }
        try claude.validateLogin(reply(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}"#))
        try codex.validateLogin(reply("", "Logged in using ChatGPT\n"))
        for bad in [
            reply("Logged in using an API key: secret"),
            reply("not logged in using ChatGPT"),
            reply("", "Logged in using ChatGPT", status: 1),
            reply(#"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#),
            reply(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","apiKeySource":"ANTHROPIC_API_KEY"}"#),
            reply(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"bedrock"}"#),
            reply("malformed")
        ] {
            XCTAssertThrowsError(try codex.validateLogin(bad))
            XCTAssertThrowsError(try claude.validateLogin(bad))
        }
    }

    func testNoCredentialsOrProviderOverridesInChildEnvironment() throws {
        let env = ["HOME": "/example", "OPENAI_API_KEY": "secret", "ANTHROPIC_API_KEY": "secret",
                   "CLAUDE_CODE_OAUTH_TOKEN": "secret", "OPENAI_BASE_URL": "secret", "CODEX_API_KEY": "secret",
                   "NODE_OPTIONS": "secret", "ANTHROPIC_AUTH_TOKEN": "secret",
                   "CLAUDE_CONFIG_DIR": "secret", "CODEX_HOME": "secret", "PATH": ".:/untrusted"]
        for tool in [SubscriptionTool.claude, .codex] {
            let subscription = Subscription(tool, executable: folder.appendingPathComponent(tool.rawValue), folder: folder)
            let clean = subscription.environment(env)
            XCTAssertEqual(clean[tool.homeVariable], folder.path)
            XCTAssertEqual(clean["HOME"], "/example")
            XCTAssertFalse(clean.values.contains("secret"))
            XCTAssertFalse(clean["PATH"]!.contains("/untrusted"))
            XCTAssertThrowsError(try subscription.arguments(model: "--help"))
        }
    }

    func testSessionMustStillBeSignedInAtGeneration() async throws {
        let mock = try stub(#"""
        if [ "$1" = login ]; then echo 'Logged in using an API key: fixture-secret' >&2; exit 0; fi
        touch "$CODEX_HOME/invoked"
        """#)
        do {
            _ = try await Generator(provider: .codex, executable: mock, folder: folder).make("Time")
            XCTFail("An API account must not trigger a subscription request")
        } catch {
            XCTAssertFalse(error.localizedDescription.contains("fixture-secret"))
            XCTAssertTrue(error.localizedDescription.contains("ChatGPT"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("invoked").path))
    }

    func testCodexReceivesRevisionsOverStdin() async throws {
        let mock = try stub(#"""
        if [ "$1" = login ]; then echo 'Logged in using ChatGPT' >&2; exit 0; fi
        test "$1" = exec
        printf '%s\n' "$@" > "$CODEX_HOME/args"
        cat > "$CODEX_HOME/request"
        echo '{"name":"Japan","title":"{time:Asia/Tokyo}","interval":"1m","menu":["Tokyo"]}'
        """#)
        let client = Generator(provider: .codex, model: "gpt-test", executable: mock, folder: folder)
        let response = try await client.make("Show 'Japan' $(echo literal)", revising: Widget("Previous", "{time}", []))
        XCTAssertEqual(response.name, "Japan")
        let args = try String(contentsOf: folder.appendingPathComponent("args"), encoding: .utf8)
        for flag in ["read-only", "--ignore-user-config", "--ephemeral", "forced_login_method=\"chatgpt\"", "gpt-test"] {
            XCTAssertTrue(args.contains(flag))
        }
        XCTAssertFalse(args.contains("Japan"))
        let request = try String(contentsOf: folder.appendingPathComponent("request"), encoding: .utf8)
        XCTAssertTrue(request.contains("Previous"))
        XCTAssertTrue(request.contains("$(echo literal)"))
    }

    func testClaudeScriptRemainsText() async throws {
        let mock = try stub(#"""
        if [ "$2" = auth ]; then
            echo '{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}'
            exit 0
        fi
        printf '%s\n' "$@" > "$CLAUDE_CONFIG_DIR/args"
        cat > "$CLAUDE_CONFIG_DIR/request"
        printf '%s\n' '{"is_error":false,"result":"{\"name\":\"Sample\",\"interval\":\"1m\",\"script\":\"#!/bin/sh\\necho hello\"}"}'
        """#)
        let client = Generator(provider: .claudeCode, executable: mock, folder: folder)
        let output = try await client.script("Change it", current: "#!/bin/sh\necho previous")
        XCTAssertEqual(output.script, "#!/bin/sh\necho hello")
        let args = try String(contentsOf: folder.appendingPathComponent("args"), encoding: .utf8)
        for flag in ["--safe-mode", "--tools\n\n", "--strict-mcp-config", "--no-session-persistence"] {
            XCTAssertTrue(args.contains(flag))
        }
        let request = try String(contentsOf: folder.appendingPathComponent("request"), encoding: .utf8)
        XCTAssertTrue(request.contains("echo previous"))
        XCTAssertTrue(request.contains("SwiftBar plugin"))
    }

    func testErrorsNeverExposeDiagnosticsAndTimeoutStopsTheCLI() async throws {
        let mock = try stub("echo 'secret: unknown option' >&2\nexit 1")
        do {
            try await Subscription(.claude, executable: mock).check()
            XCTFail("Unexpected successful check")
        } catch {
            XCTAssertFalse(error.localizedDescription.contains("secret"))
            XCTAssertTrue(error.localizedDescription.contains("Update"))
        }
        let sleeper = try stub("exec /bin/sleep 20")
        let start = Date()
        do {
            _ = try await CLIProcess().run(executable: sleeper, arguments: [], environment: [:], timeout: 0.15)
            XCTFail("Expected timeout")
        } catch {
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        }
    }

    func testMissingExecutable() async throws {
        do {
            try await Subscription(.codex, executable: folder.appendingPathComponent("missing")).check()
            XCTFail("Expected missing tool")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Install Codex")) }
    }

    func testCancellationStopsTheCLIWithoutReportingATimeout() async throws {
        let sleeper = try stub("exec /bin/sleep 20")
        let start = Date()
        let request = Task {
            try await CLIProcess().run(executable: sleeper, arguments: [], environment: [:], timeout: 10)
        }
        try await Task.sleep(for: .milliseconds(150))
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        }
    }

    func testDiagnosticsAreDrainedAndCapped() async throws {
        let command = try stub("/bin/dd if=/dev/zero bs=1024 count=256 >&2\necho ready")
        let result = try await CLIProcess().run(executable: command, arguments: [], environment: [:], timeout: 5)
        XCTAssertEqual(String(decoding: result.stdout, as: UTF8.self), "ready\n")
        XCTAssertEqual(result.stderr.count, 64_000)
    }

    func testSignInCommandQuotesCustomPaths() {
        let client = Subscription(.claude, executable: URL(fileURLWithPath: "/a b/claude"),
                                  folder: URL(fileURLWithPath: "/team's account"))
        XCTAssertEqual(client.loginCommand, "CLAUDE_CONFIG_DIR='/team'\\''s account' '/a b/claude' auth login")
    }

    func testLiveLoginAndClockWhenRequested() async throws {
        // Only the explicit local smoke run uses a person's subscription.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIPIT_TEST_SUBSCRIPTIONS"] == "1",
                          "Live tests require both CLI accounts and use plan allowances.")
        for provider in [Provider.claudeCode, .codex] {
            let widget = try await Generator(provider: provider).make("Show the current time in Tokyo. Use {time:Asia/Tokyo} in the title.")
            XCTAssertTrue(widget.title.contains("{time:Asia/Tokyo}"))
            let output = try await Plugin.preview(widget)
            XCTAssertTrue(output.title.contains(":"))
            print("\(provider.label) generated a clock and the plugin rendered its title.")
        }
    }
}
