import XCTest
@testable import PipitCore

final class CustomScriptTests: XCTestCase {
    func testOnlyReviewedPathAcceptsCode() throws {
        let script = CustomScript.example
        let bytes = try JSONEncoder().encode(script)
        XCTAssertEqual(try CustomScript.decode(bytes), script)
        XCTAssertThrowsError(try Widget.read(bytes))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try script.installReviewed(in: folder)
        XCTAssertEqual(url.lastPathComponent, "custom-office-hours.1m.sh")
        XCTAssertEqual(try Data(contentsOf: url), Data(script.script.utf8))
        XCTAssertTrue(try Installation.list(in: folder, host: .xbar).isEmpty)
        XCTAssertThrowsError(try script.installReviewed(in: folder))
        // Run only our checked-in example, never generated code.
        let process = Process()
        process.executableURL = url
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertTrue(output.contains(" of 4 open\n---\n"), output)
        for name in ["London", "Brooklyn", "Tokyo", "Mumbai"] { XCTAssertTrue(output.contains(name), output) }
    }

    func testScriptValidation() throws {
        for script in ["missing shebang", "#!/bin/zsh\n", "#!/bin/sh\necho \u{202e}"] {
            XCTAssertThrowsError(try CustomScript(name: "Sample", script: script).bytes())
        }
        let response = try JSONEncoder().encode(CustomScript.example)
        let fixture = try JSONSerialization.data(withJSONObject: ["response": String(decoding: response, as: UTF8.self)])
        let generator = Generator(provider: .ollama)
        let data = try generator.responseJSON(fixture, status: 200)
        XCTAssertEqual(try CustomScript.decode(data), .example)
        XCTAssertThrowsError(try generator.parse(fixture, status: 200))
        let request = try generator.request(for: "Group offices", custom: true)
        let body = try XCTUnwrap(request.httpBody)
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains("SwiftBar plugin"))
    }
}
