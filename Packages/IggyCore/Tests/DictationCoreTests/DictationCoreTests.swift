import XCTest
@testable import DictationCore

final class DictationCoreTests: XCTestCase {
    private func format(_ text: String, _ configure: (inout DictationSettings) -> Void = { _ in }) -> String {
        var settings = DictationSettings()
        configure(&settings)
        return TranscriptFormatter.format(text, settings: settings)
    }

    func testFillersAreRemoved() {
        XCTAssertEqual(format("um so I think, uh, we should ship it"), "So I think, we should ship it")
        XCTAssertEqual(format("Umm, hello there"), "Hello there")
    }

    func testFillerLookalikesSurvive() {
        XCTAssertEqual(format("the umbrella is under her hammer"), "The umbrella is under her hammer")
    }

    func testFillersKeptWhenDisabled() {
        XCTAssertEqual(format("um hello") { $0.removeFillers = false }, "Um hello")
    }

    func testNewLineCommands() {
        XCTAssertEqual(format("first item. New line second item new paragraph third"),
                       "First item\nSecond item\n\nThird")
    }

    func testScratchThat() {
        XCTAssertEqual(format("Let's meet Monday. Actually make it Friday scratch that. Let's meet Tuesday."),
                       "Let's meet Monday. Let's meet Tuesday.")
        XCTAssertEqual(format("totally wrong scratch that hello"), "Hello")
    }

    func testCommandsIgnoredWhenDisabled() {
        XCTAssertEqual(format("one new line two") { $0.voiceCommands = false }, "One new line two")
    }

    func testDictionaryReplacement() {
        let out = format("we use iggy pay and kubernetes daily") {
            $0.dictionary = [DictionaryEntry(heard: "iggy pay", written: "IggyPay"),
                             DictionaryEntry(written: "Kubernetes")]
        }
        XCTAssertEqual(out, "We use IggyPay and Kubernetes daily")
    }

    func testDictionaryMatchesWholeWordsOnly() {
        let out = format("the cart is in the car") { $0.dictionary = [DictionaryEntry(heard: "car", written: "CAR")] }
        XCTAssertEqual(out, "The cart is in the CAR")
    }

    func testSnippetExpansion() {
        let out = format("Send it to my email address. Thanks") {
            $0.snippets = [Snippet(trigger: "my email address", expansion: "iggy@example.com")]
        }
        XCTAssertEqual(out, "Send it to iggy@example.com. Thanks")
    }

    func testSnippetWithSpecialCharacters() {
        let out = format("price is my rate") { $0.snippets = [Snippet(trigger: "my rate", expansion: "$100\\hr")] }
        XCTAssertEqual(out, "Price is $100\\hr")
    }

    func testSpacingAndCapitals() {
        XCTAssertEqual(format("  hello   world .  how are you ?fine"), "Hello world. How are you?fine")
        XCTAssertEqual(format("version 2.5 is out. it works"), "Version 2.5 is out. It works")
    }

    func testEmpty() {
        XCTAssertEqual(format("   "), "")
        XCTAssertEqual(format("um"), "")
    }

    func testSettingsDecodeFromOlderData() throws {
        let settings = try JSONDecoder().decode(DictationSettings.self, from: Data(#"{"aiCleanup":true}"#.utf8))
        XCTAssertTrue(settings.aiCleanup)
        XCTAssertEqual(settings.localeIdentifier, "en-US")
        let round = try JSONDecoder().decode(DictationSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(round, settings)
    }

    func testCleanupRequestBody() throws {
        var settings = DictationSettings()
        settings.selectedModeID = settings.modes.first { $0.name == "Email" }!.id
        settings.dictionary = [DictionaryEntry(written: "IggyPay")]
        let data = try CleanupRequest.body(transcript: "hello \"world\"", settings: settings)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "claude-haiku-5-5")
        XCTAssertTrue((json["system"] as? String ?? "").contains("IggyPay"))
        XCTAssertTrue((json["system"] as? String ?? "").contains("email body"))
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["content"] as? String, "<transcript>\nhello \"world\"\n</transcript>")
    }

    func testCommandRequestBody() throws {
        let data = try CleanupRequest.commandBody(instruction: "make it shorter", text: "A long text.", settings: DictationSettings())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let content = try XCTUnwrap((json["messages"] as? [[String: Any]])?.first?["content"] as? String)
        XCTAssertEqual(content, "<instruction>\nmake it shorter\n</instruction>\n<text>\nA long text.\n</text>")
        let bare = try CleanupRequest.commandBody(instruction: "write a haiku", text: "", settings: DictationSettings())
        let bareJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: bare) as? [String: Any])
        XCTAssertEqual((bareJSON["messages"] as? [[String: Any]])?.first?["content"] as? String,
                       "<instruction>\nwrite a haiku\n</instruction>")
    }

    func testActiveModeFallsBack() {
        var settings = DictationSettings()
        settings.selectedModeID = UUID()
        XCTAssertEqual(settings.activeMode.name, "Default")
        settings.modes = []
        XCTAssertEqual(settings.activeMode.name, "Default")
    }

    func testCleanupResponseParsing() throws {
        let ok = Data(#"{"content":[{"type":"text","text":" Hello there. "}]}"#.utf8)
        XCTAssertEqual(try CleanupRequest.parse(ok), "Hello there.")
        let failure = Data(#"{"type":"error","error":{"type":"x","message":"bad key"}}"#.utf8)
        XCTAssertThrowsError(try CleanupRequest.parse(failure)) {
            XCTAssertEqual($0 as? CleanupRequest.ParseError, .api("bad key"))
        }
        XCTAssertThrowsError(try CleanupRequest.parse(Data("nope".utf8)))
    }
}
