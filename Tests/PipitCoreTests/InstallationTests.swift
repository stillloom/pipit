import XCTest
@testable import PipitCore

final class InstallationTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pipit-tests-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testInstallAndExecuteWithBothHosts() throws {
        let example = Widget("Tokyo time", "TYO {time:Asia/Tokyo}", ["{weekday:Asia/Tokyo}"])
        for host in PluginHost.allCases {
            let dir = folder.appendingPathComponent(host.id)
            let record = try Installation.install(example, in: dir, host: host)
            XCTAssertEqual(record.url.lastPathComponent, "pipit-tokyo-time.1m.sh")
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: record.url.path))
            XCTAssertEqual(try Installation.list(in: dir, host: host), [record])
            let process = Process()
            process.executableURL = record.url
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            XCTAssertTrue(text.hasPrefix("TYO "))
            XCTAssertTrue(text.contains("\n---\n"))
            XCTAssertTrue(text.hasSuffix("Refresh | refresh=true\n"))
            XCTAssertThrowsError(try Installation.install(example, in: dir, host: host))
            XCTAssertEqual(try Plugin.read(at: record.url), example)
            let altered = try Data(contentsOf: record.url) + Data("\n# External edit\n".utf8)
            try altered.write(to: record.url)
            XCTAssertThrowsError(try record.remove())
            XCTAssertEqual(try Data(contentsOf: record.url), altered)
            XCTAssertEqual(try Installation.list(in: dir, host: host), [])
        }
    }

    func testSharedGallerySkipsUnrelatedAndUnsafeFiles() throws {
        let widget = Widget("Fête", "{time}", ["{date}"])
        let item = try Files.share(widget, in: folder)
        XCTAssertEqual(item.lastPathComponent, "fete.pipit")
        XCTAssertThrowsError(try Files.share(widget, in: folder))
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.pipit"), withDestinationURL: item)
        try Data("not JSON".utf8).write(to: folder.appendingPathComponent("other.pipit"))
        try Data(repeating: 0, count: 33_000).write(to: folder.appendingPathComponent("large.pipit"))
        XCTAssertEqual(try Files.gallery(at: folder), [widget])
    }

    func testUpdateHonorsExternalChangesAndNameConflicts() throws {
        let original = Widget("Home time", "{time}", ["Home"])
        let record = try Installation.install(original, in: folder, host: .xbar)
        var next = original
        next.title = "{time12}"
        let updated = try record.update(to: next)
        XCTAssertEqual(updated.url, record.url)
        XCTAssertEqual(try Plugin.read(at: updated.url), next)
        XCTAssertThrowsError(try record.update(to: original))
        var conflict = next
        conflict.name = "Work time"
        _ = try Installation.install(conflict, in: folder, host: .xbar)
        XCTAssertThrowsError(try updated.update(to: conflict))
        XCTAssertEqual(try Plugin.read(at: updated.url), next)
    }

    func testInvalidFieldsAndWebRequests() async throws {
        for field in ["{time:Nowhere/Atlantis}", "{json:api}", "{unclosed", "a\n---", "title | bash=echo", "--Submenu", "{days:2030-02-29}"] {
            XCTAssertThrowsError(try Widget("Widget", field, []).validated(), field)
        }
        for url in ["http://example.org", "https://example.org | bash=echo", "https://127.0.0.1", "https://name:password@example.org", "file:///tmp/file", "https://example.org\n"] {
            XCTAssertThrowsError(try Widget("Data", "{json:ok}", [], .fifteen, source: url).validated(), url)
        }
        let feed = Widget("Temperature", "{round:current.temperature}°", [], .five, source: "https://example.org/api")
        _ = try feed.validated()
        do {
            _ = try await Plugin.preview(feed)
            XCTFail("Web previews require an explicit action.")
        } catch let error as Problem {
            XCTAssertTrue(error.localizedDescription.contains("preview"))
        }
    }

    func testInputRemainsData() async throws {
        let text = "' $(echo hello) && echo > file"
        let widget = Widget("Example", text, ["PIPIT_END", "exit 1", "A \"quote\""])
        let source = String(decoding: try Plugin.script(widget), as: UTF8.self)
        XCTAssertFalse(source.contains(text))
        let preview = try await Plugin.preview(widget)
        XCTAssertEqual(preview.title, text)
        XCTAssertEqual(preview.rows.first, "PIPIT_END")
    }

    func testWholeGallery() async throws {
        let resources = PipitResources.bundle.url(forResource: "Gallery", withExtension: nil)!
        let entries = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "pipit" }
        XCTAssertGreaterThanOrEqual(entries.count, 8)
        XCTAssertEqual(entries.count, Files.builtins.count)
        for item in entries {
            let widget = try Files.open(item)
            XCTAssertEqual(try Widget.read(widget.encoded()), widget)
            if widget.source != nil { continue }
            let output = try await Plugin.preview(widget)
            XCTAssertFalse(output.title.contains("{"))
            XCTAssertFalse(output.title.contains("NaN"))
            XCTAssertFalse(output.title.isEmpty)
            XCTAssertEqual(output.rows.count, widget.menu.count + (widget.link == nil ? 1 : 2))
        }
    }
}
