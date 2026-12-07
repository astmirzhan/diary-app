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
}
