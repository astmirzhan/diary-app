import XCTest
@testable import DiaryCore

final class ContractsTests: XCTestCase {
    func testStubExtractorFindsCapitalisedWords() async throws {
        let entities = try await StubExtractor().extract(
            from: "Сегодня с Бекой доделали K7",
            space: .personal
        )
        let names = entities.map(\.name)
        XCTAssertTrue(names.contains("Бекой"))
        XCTAssertTrue(names.contains("K7"))
        XCTAssertFalse(names.contains("Сегодня"))
        XCTAssertTrue(entities.allSatisfy { $0.kind == .person })
    }

    func testStubExtractorUsesConceptKindInKnowledge() async throws {
        let entities = try await StubExtractor().extract(
            from: "Заметка про Канело из Мексики",
            space: .knowledge
        )
        XCTAssertFalse(entities.isEmpty)
        XCTAssertTrue(entities.allSatisfy { $0.kind == .concept })
    }

    func testOldGraphJSONDecodesWithEmptyMentions() throws {
        let json = #"{"entities":[],"relations":[],"unresolvedMentions":[]}"#
        let graph = try JSONDecoder().decode(DiaryGraph.self, from: Data(json.utf8))
        XCTAssertTrue(graph.mentions.isEmpty)
    }

    func testInMemoryRepositoryDayReturnsSameNote() throws {
        let repository = InMemoryNoteRepository()
        let first = try repository.day("2026-12-06")
        try repository.save(first)
        XCTAssertEqual(try repository.day("2026-12-06").id, first.id)
        XCTAssertTrue(try repository.all(in: .knowledge).isEmpty)
    }
}
