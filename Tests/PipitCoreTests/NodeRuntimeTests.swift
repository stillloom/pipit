import XCTest
@testable import PipitCore

final class NodeRuntimeTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("Pipit home \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    private func install(_ relativePath: String, _ contents: String = "#!/bin/sh\nexit 1\n") throws -> URL {
        let path = home.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
        return path
    }

    func testSeparateNodeInstallationHandlesLoginAndGeneration() async throws {
        let launcher = try install("lib/codex.js", "#!/usr/bin/env node\n")
        let command = home.appendingPathComponent("bin/codex")
        try FileManager.default.createDirectory(at: command.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: command, withDestinationURL: launcher)
        XCTAssertTrue(NodeRuntime.isLauncher(command))

        let bare = ["PATH": command.deletingLastPathComponent().path]
        let failed = try await CLIProcess().run(executable: command, arguments: ["login", "status"],
                                                environment: bare, timeout: 5)
        XCTAssertEqual(failed.status, 127)
        XCTAssertThrowsError(try Subscription(.codex, executable: command).validateLogin(failed)) {
            XCTAssertEqual($0 as? SubscriptionIssue, .needsNode(.codex))
        }

        _ = try install(".nvm/versions/node/v9.0.0/bin/node")
        let node = try install(".nvm/versions/node/v24.0.0/bin/node", #"""
        #!/bin/sh
        set -eu
        test "$1" = "$CODEX_HOME/bin/codex"
        if [ "$2" = login ]; then echo 'Logged in using ChatGPT' >&2; exit 0; fi
        test "$2" = exec
        cat >/dev/null
        echo '{"name":"Japan","title":"{time:Asia/Tokyo}","interval":"1m","menu":["Tokyo"]}'
        """#)
        let detected = try XCTUnwrap(NodeRuntime.locate(beside: command, home: home, prefixes: []))
        XCTAssertEqual(detected.resolvingSymlinksInPath().path, node.resolvingSymlinksInPath().path)
        let generator = Generator(provider: .codex, executable: command, folder: home, node: detected)
        let widget = try await generator.make("Time in Tokyo")
        XCTAssertEqual(widget.name, "Japan")
    }

    func testManagerLocationsAndPriority() throws {
        let command = home.appendingPathComponent("bin/codex")
        let brew = home.appendingPathComponent("brew")
        func detected() -> String? {
            NodeRuntime.locate(beside: command, home: home, prefixes: [brew.path])?.resolvingSymlinksInPath().path
        }
        XCTAssertNil(detected())
        for location in [
            "brew/opt/node@22/bin", "Library/Application Support/fnm/node-versions/v22.0.0/installation/bin",
            ".asdf/installs/nodejs/22.0.0/bin", ".local/share/mise/installs/node/22.0.0/bin",
            ".volta/bin", ".local/bin", "brew/bin", "bin"
        ] {
            let node = try install(location + "/node")
            XCTAssertEqual(detected(), node.resolvingSymlinksInPath().path)
        }
    }

    func testNativeLauncherDoesNotNeedNodeOrInheritShell() throws {
        let executable = try install("codex")
        let client = Subscription(.codex, executable: executable)
        XCTAssertNil(client.node)
        let clean = client.environment(["PATH": "/untrusted", "NODE_OPTIONS": "--require /untrusted"])
        XCTAssertNil(clean["NODE_OPTIONS"])
        XCTAssertFalse(clean["PATH"]!.contains("/untrusted"))
    }

    func testMissingOverrideAndUnrelatedFailureDoNotPromptForLogin() async throws {
        let command = try install("codex", "#!/bin/sh\necho 'private details' >&2\nexit 42\n")
        let missing = home.appendingPathComponent("gone/node")
        do {
            try await Subscription(.codex, executable: command, node: missing).check()
            XCTFail("Expected missing Node.js")
        } catch {
            XCTAssertEqual(error as? SubscriptionIssue, .needsNode(.codex))
        }
        do {
            try await Subscription(.codex, executable: command).check()
            XCTFail("Expected failed check")
        } catch {
            XCTAssertEqual(error as? SubscriptionIssue, .checkFailed(.codex, 42))
            XCTAssertFalse(error.localizedDescription.contains("private details"))
        }
    }

    func testOnlyAccountErrorsOfferSignIn() {
        let client = Subscription(.codex)
        for (message, code) in [("Not logged in", 1), ("API key configured - fixture\nLogged in using ChatGPT", 0)] {
            let reply = CLIProcess.Result(status: Int32(code), stdout: Data(), stderr: Data(message.utf8))
            XCTAssertThrowsError(try client.validateLogin(reply)) {
                XCTAssertEqual($0 as? SubscriptionIssue, .signIn(.codex))
            }
        }
    }
}
