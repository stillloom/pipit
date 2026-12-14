import XCTest
@testable import PipitCore

final class ModelOptionTests: XCTestCase {
    func testCodexShowsListedModelsInPriorityOrderAndKeepsSavedID() throws {
        let catalog = Data(#"""
        {"models":[
            {"slug":"gpt-6.3-astra","display_name":"GPT-6.3-Astra","visibility":"list","priority":2},
            {"slug":"private","visibility":"hide","priority":0},
            {"slug":"fast","display_name":"Fast","visibility":"list","priority":1},
            {"slug":"fast","display_name":"Duplicate","visibility":"list","priority":3},
            {"slug":"--argument","visibility":"list"},
            {"slug":"unknown"}
        ]}
        """#.utf8)
        let available = try ModelOption.codexCatalog(catalog)
        let options = Provider.codex.modelOptions(discovered: available, including: "team-model")
        XCTAssertEqual(options.map(\.id), ["", "fast", "gpt-6.3-astra", "team-model"])
        XCTAssertEqual(options.map(\.title), ["Codex default", "Fast", "GPT-6.3 Astra", "team-model"])
    }

    func testSubscriptionDefaultsDoNotOverrideTheCLI() throws {
        for provider in [Provider.codex, .claudeCode] {
            let options = provider.modelOptions(including: "")
            XCTAssertEqual(options.first?.id, "")
            let client = Subscription(try XCTUnwrap(provider.tool))
            XCTAssertFalse(try client.arguments(model: "").contains("--model"))
            for option in options.dropFirst() {
                let args = try client.arguments(model: option.id)
                let flag = try XCTUnwrap(args.firstIndex(of: "--model"))
                XCTAssertEqual(args[flag + 1], option.id)
            }
        }
    }

    func testEveryProviderKeepsTheSelectedModelExactlyOnce() {
        for provider in Provider.allCases where provider != .builtIn {
            for selection in [provider.defaultModel, "my-provider/model:trial"] {
                let options = provider.modelOptions(including: selection)
                XCTAssertEqual(options.filter { $0.id == selection }.count, 1)
                XCTAssertEqual(Set(options.map(\.id)).count, options.count)
            }
        }
        XCTAssertEqual(Provider.builtIn.modelOptions(including: ""), [])
    }

    func testOllamaUsesOnlyLocalNamesAndTheSavedSelection() {
        XCTAssertEqual(Provider.ollama.modelOptions(including: "").map(\.id), [""])
        let available = [ModelOption("local:v1"), ModelOption("other:7b"), ModelOption("local:v1")]
        let options = Provider.ollama.modelOptions(discovered: available, including: "local:v1")
        XCTAssertEqual(options.map(\.id), ["local:v1", "other:7b"])
        XCTAssertEqual(Provider.ollama.modelOptions(including: "custom:8b").first?.id, "custom:8b")
    }

    func testAPIRequestsUseTheSelectedID() throws {
        for provider in [Provider.openAI, .claude] {
            let choices = provider.modelOptions(including: provider.defaultModel)
            for option in choices {
                let client = Generator(provider: provider, model: option.id, key: "fixture")
                let request = try client.request(for: "Tokyo")
                let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
                XCTAssertEqual(body?["model"] as? String, option.id)
            }
        }
    }
}
