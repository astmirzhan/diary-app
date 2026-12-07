import XCTest
@testable import DiaryCore

/// C2, M6, UI M8: saving never loses text written outside the editor.
final class NoteConflictsTests: XCTestCase {
    private var root: URL!
    private var paths: SpacePaths!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("conflicts-\(UUID().uuidString)")
        paths = SpacePaths(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func dayURL(_ day: String) -> URL {
        paths.notesDirectory(for: .personal).appendingPathComponent("\(day).md")
    }

    /// Appends text to a file the way another app would.
    private func appendOutside(_ text: String, to url: URL) throws {
        let current = try String(contentsOf: url, encoding: .utf8)
        try (current + text).write(to: url, atomically: true, encoding: .utf8)
    }

    private func body(of day: String) throws -> String {
        try FileNoteRepository(paths: paths).day(day).body
    }

    func testOutsideEditIsMergedNotOverwritten() throws {
        let repo = FileNoteRepository(paths: paths)
        var today = try repo.day("2026-12-07")
        today.body = "Morning run."
        try repo.save(today)
        let base = today

        try appendOutside("\nCall with Beka about K7\n", to: dayURL("2026-12-07"))
        var draft = base
        draft.body = "Morning run.\n\nTired."

        let saved = try NoteConflicts.save(draft, base: base, in: repo)
        XCTAssertEqual(saved.id, base.id)
        XCTAssertTrue(saved.body.contains("Call with Beka about K7"))
        XCTAssertTrue(saved.body.hasSuffix("Tired."))
        XCTAssertEqual(saved.body.components(separatedBy: "Morning run.").count, 2, "no duplicated text")
        XCTAssertEqual(try body(of: "2026-12-07"), saved.body)
    }

    func testEditorThatAlreadySawTheDiskVersionJustSaves() throws {
        // A note opened from a newer all() list: the repository baseline is older than the editor's base.
        let repo = FileNoteRepository(paths: paths)
        var note = try repo.day("2026-12-07")
        note.body = "One."
        try repo.save(note)
        try appendOutside("\nTwo.\n", to: dayURL("2026-12-07"))
        let base = try XCTUnwrap(repo.all(in: .personal).first)
        XCTAssertTrue(base.body.contains("Two."))
        XCTAssertThrowsError(try repo.save(base)) { error in
            guard case .changedOnDisk = error as? NoteStorageError else { return XCTFail("\(error)") }
        }

        var draft = base
        draft.body = "One.\n\nThree."  // the user deleted "Two." in the editor
        let saved = try NoteConflicts.save(draft, base: base, in: repo)
        XCTAssertEqual(saved.body, "One.\n\nThree.")
        XCTAssertEqual(try body(of: "2026-12-07"), "One.\n\nThree.")
    }

    func testDayFileThatAppearedIsMergedWithItsOwnID() throws {
        let repo = FileNoteRepository(paths: paths)
        let fresh = try repo.day("2026-12-07")  // no file yet: Today starts a new note
        let other = FileNoteRepository(paths: paths)
        var appeared = try other.day("2026-12-07")
        appeared.body = "Written on the other Mac."
        try other.save(appeared)

        var draft = fresh
        draft.body = "Typed here."
        draft.mood = 7
        let saved = try NoteConflicts.save(draft, base: fresh, in: repo)
        XCTAssertEqual(saved.id, appeared.id)
        XCTAssertEqual(saved.body, "Written on the other Mac.\n\nTyped here.")
        XCTAssertEqual(saved.mood, 7)
    }

    func testShortDraftInsideALongerParagraphIsNotDropped() throws {
        // M6: "Устал" is a substring of the disk text, but not a paragraph of it.
        let repo = FileNoteRepository(paths: paths)
        let fresh = try repo.day("2026-12-07")
        let other = FileNoteRepository(paths: paths)
        var appeared = try other.day("2026-12-07")
        appeared.body = "Очень Устал на работе."
        try other.save(appeared)

        var draft = fresh
        draft.body = "Устал"
        let saved = try NoteConflicts.save(draft, base: fresh, in: repo)
        XCTAssertEqual(saved.body, "Очень Устал на работе.\n\nУстал")
    }

    func testTypedParagraphAlreadyOnDiskIsNotDuplicated() throws {
        let repo = FileNoteRepository(paths: paths)
        let fresh = try repo.day("2026-12-07")
        let other = FileNoteRepository(paths: paths)
        var appeared = try other.day("2026-12-07")
        appeared.body = "Gym.\n\nTyped here."
        try other.save(appeared)

        var draft = fresh
        draft.body = "Typed here."
        let saved = try NoteConflicts.save(draft, base: fresh, in: repo)
        XCTAssertEqual(saved.body, "Gym.\n\nTyped here.")
    }

    func testSecondEditorOnTheSameNoteDoesNotOverwriteTheFirst() throws {
        // UI M8: Today saved "B"; the Days editor was built before that save and types "C".
        let repo = FileNoteRepository(paths: paths)
        var note = try repo.day("2026-12-07")
        note.body = "A"
        try repo.save(note)
        let daysBase = note

        var today = note
        today.body = "A\n\nB"
        let todaySaved = try NoteConflicts.save(today, base: note, in: repo)
        XCTAssertEqual(todaySaved.body, "A\n\nB")

        var days = daysBase
        days.body = "A\n\nC"
        let saved = try NoteConflicts.save(days, base: daysBase, in: repo)
        XCTAssertEqual(saved.body, "A\n\nB\n\nC")
    }

    func testDiskVersionOfAnUnchangedNote() throws {
        let repo = FileNoteRepository(paths: paths)
        var note = try repo.day("2026-12-07")
        note.body = "One."
        try repo.save(note)
        XCTAssertEqual(try NoteConflicts.diskVersion(of: note, in: repo), note)

        try appendOutside("\nTwo.\n", to: dayURL("2026-12-07"))
        let disk = try NoteConflicts.diskVersion(of: note, in: repo)
        XCTAssertEqual(disk.id, note.id)
        XCTAssertTrue(disk.body.contains("Two."))
        // The editor now shows the disk version, so its next save goes through.
        var draft = disk
        draft.body += "\n\nThree."
        XCTAssertNoThrow(try repo.save(draft))
    }

    func testDiskVersionOfAFreshTodayPicksUpTheAppearedFile() throws {
        let repo = FileNoteRepository(paths: paths)
        let fresh = try repo.day("2026-12-07")
        let other = FileNoteRepository(paths: paths)
        var appeared = try other.day("2026-12-07")
        appeared.body = "From iCloud."
        try other.save(appeared)

        let disk = try NoteConflicts.diskVersion(of: fresh, in: repo)
        XCTAssertEqual(disk.id, appeared.id)
        XCTAssertEqual(disk.body, "From iCloud.")
    }
    // MARK: - Re-review N1, N2

    /// Autosaves the way the editor does: base is the tracker's last saved value.
    private func autosave(_ draft: Note, base: inout Note, in repo: NoteRepository) throws -> Note {
        let saved = try NoteConflicts.save(draft, base: base, in: repo)
        base = NoteConflicts.sameContent(saved, draft) ? draft : saved
        return saved
    }

    func testReturnPauseTypeDoesNotDuplicate() throws {
        let repo = FileNoteRepository(paths: paths)
        var base = try repo.day("2026-12-07")
        var draft = base
        draft.body = "Morning run."
        _ = try autosave(draft, base: &base, in: repo)
        draft.body = "Morning run.\n"          // Return, pause: autosave
        _ = try autosave(draft, base: &base, in: repo)
        draft.body = "Morning run.\nSecond line"  // type
        let saved = try autosave(draft, base: &base, in: repo)
        XCTAssertEqual(saved.body, "Morning run.\nSecond line")
        XCTAssertEqual(try body(of: "2026-12-07"), "Morning run.\nSecond line")
    }

    func testEditAfterTrailingBlankLinesDoesNotDuplicateKnowledge() throws {
        let repo = FileNoteRepository(paths: paths)
        var base = Note(space: .knowledge, kind: .note)
        var draft = base
        draft.body = "Idea one\n\n"
        _ = try autosave(draft, base: &base, in: repo)
        draft.body = "Idea one, refined"
        let saved = try autosave(draft, base: &base, in: repo)
        XCTAssertEqual(saved.body, "Idea one, refined")
        XCTAssertEqual(try repo.all(in: .knowledge).first?.body, "Idea one, refined")
    }

    func testActivationDoesNotReloadAnEditorEndingInANewline() throws {
        let repo = FileNoteRepository(paths: paths)
        var base = try repo.day("2026-12-07")
        var draft = base
        draft.body = "\nMorning run.\n"
        _ = try autosave(draft, base: &base, in: repo)
        XCTAssertEqual(try NoteConflicts.diskVersion(of: base, in: repo), base)
    }

    func testEmptyDayFileThatAppearedDoesNotBlockSaving() throws {
        let repo = FileNoteRepository(paths: paths)
        let fresh = try repo.day("2026-12-07")
        let other = FileNoteRepository(paths: paths)
        let appeared = try other.day("2026-12-07")
        try other.save(appeared)  // an empty day file, e.g. Obsidian Daily Notes without a template

        XCTAssertEqual(try NoteConflicts.diskVersion(of: fresh, in: repo).id, appeared.id)
        var draft = fresh
        draft.body = "Typed here."
        let saved = try NoteConflicts.save(draft, base: fresh, in: repo)
        XCTAssertEqual(saved.id, appeared.id)
        XCTAssertEqual(saved.body, "Typed here.")
        XCTAssertEqual(try body(of: "2026-12-07"), "Typed here.")
    }
}
