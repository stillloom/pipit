import XCTest
@testable import PipitCore

final class MenuBarTests: XCTestCase {
    private let usage = """
    AI 38% | color=#48B473
    ---
    Codex
    --5h · 38% used | color=green
    ----Resets at 9:30 | color=gray
    -----
    --7d · 93% used | color=red
    Account | href=https://example.com/usage?id=2
    ---
    Refresh | refresh=true
    """

    func testUsageMenu() throws {
        let menu = try WidgetMenuContent(scriptOutput: Data(usage.utf8))
        XCTAssertEqual(menu.title, "AI 38%")
        XCTAssertEqual(menu.color, "#48b473")
        XCTAssertEqual(menu.rows.count, 4)
        let rows = menu.rows[0].children
        XCTAssertEqual(rows.map(\.text), ["5h · 38% used", "", "7d · 93% used"])
        XCTAssertEqual(rows.map(\.color), ["green", nil, "red"])
        XCTAssertEqual(rows.first?.children.first?.text, "Resets at 9:30")
        XCTAssertTrue(rows[1].isSeparator)
        XCTAssertEqual(menu.rows[1].link?.absoluteString, "https://example.com/usage?id=2")
        XCTAssertTrue(menu.rows[2].isSeparator)
        XCTAssertTrue(menu.rows[3].refresh)
    }

    func testNoExecutableActionsOrUnsafeLinks() throws {
        let text = """
        Sample
        ---
        Local | href=file:///tmp/example
        Open | href=app://settings
        Account | href=https://name:password@example.com/
        Action | bash=/bin/echo param1=test terminal=false
        """
        let menu = try WidgetMenuContent(scriptOutput: Data(text.utf8))
        XCTAssertTrue(menu.rows.allSatisfy { $0.link == nil })
        XCTAssertEqual(menu.rows.filter(\.refresh).map(\.text), ["Refresh"])
        XCTAssertEqual(menu.rows[3].text, "Action")
        XCTAssertFalse(menu.rows[3].refresh)
        let simple = try WidgetMenuContent(scriptOutput: Data("Hello\n".utf8))
        XCTAssertEqual(simple.rows.map(\.text), ["Refresh"])
        for bad in ["", "---\n", " | color=blue\n", String(repeating: "x\n", count: 503)] {
            XCTAssertThrowsError(try WidgetMenuContent(scriptOutput: Data(bad.utf8)))
        }
    }

    func testStandardWidgetKeepsLinkAndRefreshSeparate() throws {
        let output = Output(title: "Tokyo", rows: ["Monday", "Open example.com", "Refresh"])
        let menu = WidgetMenuContent(output: output, link: "https://example.com")
        XCTAssertEqual(menu.rows.map(\.text), ["Monday", "Open example.com", "", "Refresh"])
        XCTAssertEqual(menu.rows[1].link?.host, "example.com")
        XCTAssertTrue(menu.rows[3].refresh)
    }

    func testImportSavedDraftAndRunReviewedCopy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let script = CustomScript(name: "AI Usage", interval: .five, script: "#!/bin/zsh -f\n/bin/cat <<'END'\n\(usage)\nEND\n")
        let file = directory.appendingPathComponent(script.filename + ".txt")
        try Data(script.script.utf8).write(to: file)
        let copy = try CustomScript.open(file)
        XCTAssertEqual(copy, script)
        try Data("#!/bin/sh\necho Replaced\n".utf8).write(to: file)
        let menu = try await copy.runReviewed()
        XCTAssertEqual(menu, try WidgetMenuContent(scriptOutput: Data(usage.utf8)))
        let example = try await CustomScript.example.runReviewed()
        XCTAssertTrue(example.title.hasSuffix(" of 4 open"))
        XCTAssertTrue(example.rows.last?.refresh == true)
    }

    func testScriptFailureDoesNotDiscloseStandardError() async throws {
        let script = CustomScript(name: "Offline", script: "#!/bin/sh\necho private >&2\nexit 17\n")
        do {
            _ = try await script.runReviewed()
            XCTFail("Script failed")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("17"))
            XCTAssertFalse(error.localizedDescription.contains("private"))
        }
    }

    func testPauseCancellationDoesNotWaitForScript() async throws {
        let script = CustomScript(name: "Slow", script: "#!/bin/sh\nexec /bin/sleep 40\n")
        let task = Task { try await script.runReviewed() }
        try await Task.sleep(for: .milliseconds(200))
        let start = Date()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            XCTAssertLessThan(Date().timeIntervalSince(start), 4)
        }
    }

    func testRestorePausedAndChangedCopies() throws {
        let suite = "pipit.tests.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let store = PinStore(directory: folder, defaults: defaults)
        let clock = Pin(.widget(Widget("Clock", "{time}", [])))
        let example = Pin(.script(.example))
        let paused = Pin(.script(.example), enabled: false)
        let items = [clock, example, paused]
        XCTAssertEqual(try store.load(), [])
        try store.save(items)
        XCTAssertEqual(try PinStore(directory: folder, defaults: defaults).load(), items)

        let changed = Pin(.script(CustomScript(name: "New", script: "#!/bin/sh\necho changed")), id: example.id)
        var reenabled = paused
        reenabled.enabled = true
        let file = folder.appendingPathComponent("MenuBar.json")
        try JSONEncoder().encode([clock, changed, reenabled]).write(to: file)
        var recovered = try store.load()
        XCTAssertEqual(recovered[0], clock)
        XCTAssertTrue(recovered[1].needsReview)
        XCTAssertTrue(recovered[2].needsReview)
        XCTAssertEqual(recovered.map(\.enabled), [true, false, false])
        try store.save(recovered)
        recovered[1].enabled = true
        XCTAssertThrowsError(try store.save(recovered))
        XCTAssertTrue(try store.load()[1].needsReview)
        try store.save([clock, example])
        XCTAssertEqual(try store.load(), [clock, example])
        try JSONEncoder().encode([clock, clock]).write(to: file)
        XCTAssertThrowsError(try store.load())
    }
}
