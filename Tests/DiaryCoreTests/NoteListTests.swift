import XCTest
@testable import DiaryCore

/// Re-review N5: a list read in the background never replaces newer saved notes.
final class NoteListTests: XCTestCase {
    func testNewerSavesWinOverTheLoadedList() {
        let base = Date(timeIntervalSince1970: 1000)
        let a = Note(space: .knowledge, kind: .note, created: base, body: "old a")
        let b = Note(space: .knowledge, kind: .note, created: base.addingTimeInterval(10), body: "b")
        var newerA = a
        newerA.body = "new a"
        let c = Note(space: .knowledge, kind: .note, created: base.addingTimeInterval(20), body: "c, saved during the load")

        let merged = NoteList.merge(loaded: [b, a], newer: [newerA, c])
        XCTAssertEqual(merged.map(\.body), ["c, saved during the load", "b", "new a"])
    }

    func testLoadedListIsKeptWithoutNewerSaves() {
        let a = Note(space: .knowledge, kind: .note, body: "a")
        XCTAssertEqual(NoteList.merge(loaded: [a], newer: []), [a])
    }
}
