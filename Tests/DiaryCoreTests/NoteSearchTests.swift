import XCTest
@testable import DiaryCore

final class NoteSearchTests: XCTestCase {
    func testSearchIgnoresCaseAndPartialWord() {
        let note = Note(space: .knowledge, kind: .note, body: "Канело из Мексики")
        XCTAssertEqual(NoteSearch.search("мексики", in: [note]).map(\.id), [note.id])
        XCTAssertEqual(NoteSearch.search("МЕКСИК", in: [note]).count, 1)
        XCTAssertEqual(NoteSearch.search("КАНЕЛО", in: [note]).count, 1)
    }

    func testSearchIsCaseInsensitive() {
        let note = Note(space: .knowledge, kind: .note, body: "Канело из Мексике")
        XCTAssertEqual(NoteSearch.search("мексика", in: [note]).map(\.id), [note.id])
    }

    func testAllWordsMustMatch() {
        let note = Note(space: .knowledge, kind: .note, body: "Канело из Мексики")
        XCTAssertEqual(NoteSearch.search("канело мексика", in: [note]).count, 1)
        XCTAssertTrue(NoteSearch.search("канело колумбия", in: [note]).isEmpty)
    }

    func testEmptyQueryReturnsNothing() {
        let note = Note(space: .knowledge, kind: .note, body: "text")
        XCTAssertTrue(NoteSearch.search("  ", in: [note]).isEmpty)
    }
}
