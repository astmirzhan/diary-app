import XCTest
@testable import DiaryCore

final class MLXExtractorParsingTests: XCTestCase {
    func testParsesValidOutput() {
        let json = #"{"entities":[{"name":"Мексика","surface":"из Мексики","kind":"place","paragraph":0}]}"#
        XCTAssertEqual(ExtractionOutputParser.parse(json), [
            ExtractedEntity(name: "Мексика", surface: "из Мексики", kind: .place, paragraph: 0)
        ])
    }

    func testParsesOutputWrappedInProseAndCodeFences() {
        let text = """
        Here are the entities:
        ```json
        {"entities":[{"name":"Канело","surface":"Канело","kind":"person","paragraph":1}]}
        ```
        Done.
        """
        XCTAssertEqual(ExtractionOutputParser.parse(text).map(\.name), ["Канело"])
    }

    func testIgnoresThinkingBlock() {
        let text = #"<think>{"entities":[{"name":"X","surface":"X","kind":"person","paragraph":0}]}</think>{"entities":[]}"#
        XCTAssertEqual(ExtractionOutputParser.parse(text), [])
    }

    func testDropsUnknownKindAndKeepsTheRest() {
        let json = #"{"entities":[{"name":"A","surface":"A","kind":"vehicle","paragraph":0},{"name":"B","surface":"B","kind":"topic","paragraph":0}]}"#
        XCTAssertEqual(ExtractionOutputParser.parse(json).map(\.name), ["B"])
    }

    func testFillsMissingSurfaceAndParagraph() {
        let json = #"{"entities":[{"name":"Бека","kind":"person"}]}"#
        XCTAssertEqual(ExtractionOutputParser.parse(json), [
            ExtractedEntity(name: "Бека", surface: "Бека", kind: .person, paragraph: 0)
        ])
    }

    func testInvalidJSONGivesNothing() {
        XCTAssertEqual(ExtractionOutputParser.parse("not json {oops"), [])
        XCTAssertEqual(ExtractionOutputParser.parse(""), [])
    }

    func testAcceptsBareArray() {
        let text = #"[{"name":"Канело","surface":"Канело","kind":"person","paragraph":0}]"#
        XCTAssertEqual(ExtractionOutputParser.parse(text).map(\.name), ["Канело"])
    }
    // MARK: - Strict parsing (I3)

    func testStrictParseTellsEmptyFromUnreadable() {
        XCTAssertEqual(ExtractionOutputParser.parseStrict(#"{"entities":[]}"#), [])
        XCTAssertEqual(ExtractionOutputParser.parseStrict("[]"), [])
        XCTAssertNil(ExtractionOutputParser.parseStrict("Sure! The note is about a morning run."))
        XCTAssertNil(ExtractionOutputParser.parseStrict(""))
    }

    func testStrictParseRejectsTruncatedOutput() {
        let truncated = #"{"entities":[{"name":"Бека","surface":"Бекой","kind":"person","paragraph":0},{"name":"K7","surf"#
        XCTAssertNil(ExtractionOutputParser.parseStrict(truncated))
        XCTAssertEqual(ExtractionOutputParser.parse(truncated), [], "parse keeps returning [] for API compatibility")
    }

    func testStrictParseKeepsValidItems() {
        let json = #"{"entities":[{"name":"A","surface":"A","kind":"vehicle","paragraph":0},{"name":"B","kind":"topic"}]}"#
        XCTAssertEqual(ExtractionOutputParser.parseStrict(json)?.map(\.name), ["B"])
    }

    // MARK: - Prompt and cache version (C1, M4)

    func testPromptGoesIntoTheUserTurn() {
        XCTAssertEqual(
            ExtractionPrompt.userTurn(prompt: "Extract entities.", note: "Морнинг ран."),
            "Extract entities.\n\nNote:\nМорнинг ран."
        )
    }

    func testVersionDependsOnModelAndBothPrompts() {
        let base = ExtractionPrompt.version(model: "gemma-2-9b-it-4bit", prompts: ["p", "k"])
        XCTAssertTrue(base.hasPrefix("gemma-2-9b-it-4bit/"))
        XCTAssertEqual(base, ExtractionPrompt.version(model: "gemma-2-9b-it-4bit", prompts: ["p", "k"]))
        XCTAssertNotEqual(base, ExtractionPrompt.version(model: "gemma-2-9b-it-4bit", prompts: ["p", "k2"]))
        XCTAssertNotEqual(base, ExtractionPrompt.version(model: "gemma-2-9b-it-4bit", prompts: ["p2", "k"]))
        XCTAssertNotEqual(base, ExtractionPrompt.version(model: "other", prompts: ["p", "k"]))
        XCTAssertNotEqual(
            ExtractionPrompt.version(model: "m", prompts: ["ab", "c"]),
            ExtractionPrompt.version(model: "m", prompts: ["a", "bc"])
        )
    }
}
