import XCTest
@testable import PipitCore

final class GeneratorTests: XCTestCase {
    func testProviderRequestsAndResponses() throws {
        let widget = Widget("Clock", "{time}", ["{date}"])
        let payload = String(decoding: try widget.encoded(), as: UTF8.self)
        for provider in [Provider.claude, .openAI, .ollama] {
            let generator = Generator(provider: provider, key: "test-key")
            let request = try generator.request(for: "Show the date", revising: widget)
            let body = try XCTUnwrap(request.httpBody)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["model"] as? String, provider.defaultModel)
            XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("test-key"))
            let response: [String: Any]
            switch provider {
            case .openAI:
                XCTAssertEqual(request.url?.host, "api.openai.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
                XCTAssertEqual(object["store"] as? Bool, false)
                response = ["output": [["type": "reasoning"], ["type": "message", "content": [["type": "output_text", "text": payload]]]]]
            case .claude:
                XCTAssertEqual(request.url?.host, "api.anthropic.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
                response = ["content": [["type": "thinking"], ["type": "text", "text": payload]]]
            case .ollama:
                XCTAssertEqual(request.url?.host, "127.0.0.1")
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"))
                XCTAssertEqual(object["stream"] as? Bool, false)
                response = ["response": payload]
            case .builtIn, .codex, .claudeCode: return XCTFail()
            }
            let bytes = try JSONSerialization.data(withJSONObject: response)
            XCTAssertEqual(try generator.parse(bytes, status: 200), widget)
            for status in [301, 403, 429, 503] {
                XCTAssertThrowsError(try generator.parse(bytes, status: status))
            }
        }
    }

    func testInvalidModels() throws {
        XCTAssertThrowsError(try Generator(provider: .claude).request(for: "Clock"))
        let local = Generator(provider: .ollama)
        XCTAssertThrowsError(try local.parse(Data(#"{"response":"plain text"}"#.utf8), status: 200))
        XCTAssertThrowsError(try local.parse(Data(#"{"response":"{\"unsupported\":true}"}"#.utf8), status: 200))
    }

    func testNoKeyWishes() async throws {
        let builtIn = Generator(provider: .builtIn)
        let multi = try await builtIn.make("Time in Tokyo and London")
        XCTAssertTrue(multi.title.contains("Asia/Tokyo"))
        XCTAssertTrue(multi.title.contains("Europe/London"))
        let revision = try await builtIn.make("Switch to 12-hour time", revising: multi)
        XCTAssertTrue(revision.title.contains("{time12:"))
        let countdown = try await builtIn.make("Days until 2030-09-21")
        XCTAssertEqual(countdown.title, "{days:2030-09-21} days")
        let moon = try await builtIn.make("Show the moon")
        XCTAssertEqual(moon.name, "Moon phase")
        do {
            _ = try await builtIn.make("Forecast for tomorrow")
            XCTFail("Unsupported requests should stay on device")
        } catch { XCTAssertTrue(error is Problem) }
    }
}
