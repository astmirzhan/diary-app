import XCTest
@testable import DiaryCore

final class StorageTests: XCTestCase {
    private func tempRoot() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("diary-storage-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testEncodeDecodeRoundTrip() throws {
        let note = Note(
            space: .personal, kind: .day,
            created: Date(timeIntervalSince1970: 1_800_000_000),
            day: "2026-12-06", body: "Сегодня с Бекой доделали K7.\n\nВечером гулял.",
            weight: 72.5, mood: 7
        )
        let decoded = try XCTUnwrap(
            NoteMarkdown.decode(NoteMarkdown.encode(note), space: .personal, kind: .day)
        )
        XCTAssertEqual(decoded, note)
    }

    func testDecodeKeepsUnknownKeys() throws {
        let text = """
        ---
        id: 11111111-1111-1111-1111-111111111111
        created: 2026-12-06T10:00:00Z
        day: 2026-12-06
        tags: x
        ---

        Hello
        """
        let note = try XCTUnwrap(NoteMarkdown.decode(text, space: .personal, kind: .day))
        XCTAssertEqual(note.extraFrontMatter["tags"], "x")
        XCTAssertNil(note.weight)
        XCTAssertNil(note.mood)
        XCTAssertEqual(note.body, "Hello")
        XCTAssertTrue(NoteMarkdown.encode(note).contains("tags: x"))
    }

    func testDayReturnsSameNoteForSameDate() throws {
        let repo = FileNoteRepository(paths: SpacePaths(root: tempRoot()))
        var note = try repo.day("2026-12-06")
        note.body = "text"
        try repo.save(note)
        let again = try repo.day("2026-12-06")
        XCTAssertEqual(again.id, note.id)
        XCTAssertEqual(try repo.all(in: .personal).count, 1)
    }

    func testSpacesAreSeparate() throws {
        let repo = FileNoteRepository(paths: SpacePaths(root: tempRoot()))
        try repo.save(Note(space: .knowledge, kind: .note, body: "idea"))
        XCTAssertTrue(try repo.all(in: .personal).isEmpty)
        XCTAssertEqual(try repo.all(in: .knowledge).count, 1)
    }

    func testLegacyMigrationMovesEntriesIntoPersonalDays() throws {
        let root = tempRoot()
        let legacy = EntryStore(directory: root.appendingPathComponent("entries"))
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try legacy.save(DiaryEntry(createdAt: base.addingTimeInterval(60), body: "second"))
        try legacy.save(DiaryEntry(createdAt: base, body: "first"))
        let paths = SpacePaths(root: root.appendingPathComponent("new"))
        let count = try LegacyMigration.migrate(
            legacyEntries: root.appendingPathComponent("entries"), into: paths
        )
        XCTAssertEqual(count, 2)
        let days = try FileNoteRepository(paths: paths).all(in: .personal)
        XCTAssertEqual(days.count, 1)
        let body = days[0].body
        XCTAssertTrue(body.contains("first") && body.contains("second"))
        XCTAssertLessThan(
            body.range(of: "first")!.lowerBound, body.range(of: "second")!.lowerBound
        )
        XCTAssertEqual(try legacy.load().count, 2, "legacy folder is kept")
    }

    func testNoteWithoutIDLoadsAndGetsStableID() throws {
        let paths = SpacePaths(root: tempRoot())
        let dir = paths.notesDirectory(for: .knowledge)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "---\ntags: x\n---\n\nFrom Obsidian".write(
            to: dir.appendingPathComponent("idea.md"), atomically: true, encoding: .utf8
        )
        let repo = FileNoteRepository(paths: paths)
        let first = try XCTUnwrap(try repo.all(in: .knowledge).first)
        let second = try XCTUnwrap(try repo.all(in: .knowledge).first)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(first.body, "From Obsidian")
        XCTAssertEqual(first.extraFrontMatter["tags"], "x")
        XCTAssertEqual(try repo.all(in: .knowledge).count, 1)
    }

    func testOutsideFileKeepsItsName() throws {
        let paths = SpacePaths(root: tempRoot())
        let dir = paths.notesDirectory(for: .knowledge)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "---\ntags: x\n---\n\nFrom Obsidian".write(
            to: dir.appendingPathComponent("idea.md"), atomically: true, encoding: .utf8
        )
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        note.body = "edited"
        try repo.save(note)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files, ["idea.md"])
        XCTAssertEqual(try repo.all(in: .knowledge).first?.body, "edited")
        try repo.delete(note)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    }

    private func writeOutside(_ paths: SpacePaths, _ space: Space, _ name: String, _ text: String) throws -> URL {
        let dir = paths.notesDirectory(for: space)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testYAMLListsAndBlocksSurviveLoadAndSave() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\ntags:\n  - history\n  - psy\nsummary: |\n  line one\n  line two\naliases: [a, \"b: c\"]\n# comment\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "idea.md", text)
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        let onDisk = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(onDisk.contains("tags:\n  - history\n  - psy"))
        note.body = "edited"
        try repo.save(note)
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(saved.contains("tags:\n  - history\n  - psy\n"))
        XCTAssertTrue(saved.contains("summary: |\n  line one\n  line two\n"))
        XCTAssertTrue(saved.contains("aliases: [a, \"b: c\"]"))
        XCTAssertTrue(saved.contains("# comment"))
        XCTAssertTrue(saved.hasSuffix("edited\n"))
    }

    func testFileWithoutFrontMatterIsNotRewrittenOnLoad() throws {
        let paths = SpacePaths(root: tempRoot())
        let url = try writeOutside(paths, .knowledge, "plain.md", "Just text\nno front matter")
        let first = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first)
        let second = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first)
        XCTAssertEqual(first.id, second.id, "path-derived id is stable")
        XCTAssertEqual(first.body, "Just text\nno front matter")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Just text\nno front matter")
    }

    func testUnparsableFrontMatterIsNotRewrittenOnLoad() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nstray line\ntitle: x\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "odd.md", text)
        _ = try FileNoteRepository(paths: paths).all(in: .knowledge)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text)
    }

    func testBOMAndCRLFDecode() throws {
        let text = "\u{FEFF}---\r\nid: 11111111-1111-1111-1111-111111111111\r\ncreated: 2026-12-06T10:00:00Z\r\n---\r\n\r\nHello\r\n"
        let note = try XCTUnwrap(NoteMarkdown.decode(text, space: .knowledge, kind: .note))
        XCTAssertEqual(note.id.uuidString, "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(note.body, "Hello")
    }

    func testUnreadableKnownValuesAreKept() throws {
        let text = "---\nid: \"11111111-1111-1111-1111-111111111111\"\nweight: 72,5\nmood: 7.0\n---\n\nx"
        let note = try XCTUnwrap(NoteMarkdown.decode(text, space: .personal, kind: .day))
        XCTAssertEqual(note.id.uuidString, "11111111-1111-1111-1111-111111111111")
        let again = NoteMarkdown.encode(note)
        XCTAssertTrue(again.contains("weight: 72,5"))
        XCTAssertTrue(again.contains("mood: 7.0"))
    }

    func testPlainDayFileIsNeverOverwrittenByNewNote() throws {
        let paths = SpacePaths(root: tempRoot())
        let url = try writeOutside(paths, .personal, "2026-12-06.md", "outside text, no front matter")
        let repo = FileNoteRepository(paths: paths)
        var today = try repo.day("2026-12-06")
        XCTAssertEqual(today.body, "outside text, no front matter")
        today.body += "\nmore"
        try repo.save(today)
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("outside text, no front matter\nmore"))
    }

    func testSaveOfUnknownNoteOverExistingFileThrows() throws {
        let paths = SpacePaths(root: tempRoot())
        let url = try writeOutside(paths, .personal, "2026-12-06.md", "precious")
        let repo = FileNoteRepository(paths: paths)
        let fresh = Note(space: .personal, kind: .day, day: "2026-12-06", body: "new")
        XCTAssertThrowsError(try repo.save(fresh)) {
            XCTAssertEqual($0 as? NoteStorageError, .wouldOverwrite(url))
        }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "precious")
    }

    func testUnreadableDayFileThrows() throws {
        let paths = SpacePaths(root: tempRoot())
        let dir = paths.notesDirectory(for: .personal)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("2026-12-06.md")
        try Data([0xff, 0xfe, 0xfa]).write(to: url)
        XCTAssertThrowsError(try FileNoteRepository(paths: paths).day("2026-12-06")) {
            XCTAssertEqual($0 as? NoteStorageError, .unreadable(url))
        }
    }

    func testICloudPlaceholderThrowsNotDownloaded() throws {
        let paths = SpacePaths(root: tempRoot())
        let dir = paths.notesDirectory(for: .personal)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent(".2026-12-06.md.icloud"))
        let repo = FileNoteRepository(paths: paths)
        XCTAssertThrowsError(try repo.day("2026-12-06")) {
            XCTAssertEqual($0 as? NoteStorageError, .notDownloaded(dir.appendingPathComponent("2026-12-06.md")))
        }
        XCTAssertThrowsError(try repo.save(Note(space: .personal, kind: .day, day: "2026-12-06")))
    }

    func testMigrationSkipsUnreadableDayAndReportsIt() throws {
        let root = tempRoot()
        let legacyDir = root.appendingPathComponent("entries")
        let legacy = EntryStore(directory: legacyDir)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try legacy.save(DiaryEntry(createdAt: base, body: "legacy text"))
        let paths = SpacePaths(root: root.appendingPathComponent("new"))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: base)
        let dir = paths.notesDirectory(for: .personal)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(day).md")
        try Data([0xff, 0xfe, 0xfa]).write(to: url)
        let report = try LegacyMigration.migrateReporting(legacyEntries: legacyDir, into: paths)
        XCTAssertEqual(report, MigrationReport(migrated: 0, skippedDays: [day]))
        XCTAssertEqual(try Data(contentsOf: url), Data([0xff, 0xfe, 0xfa]))
    }

    func testSameIDInTwoSpacesDoesNotLeak() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nid: 11111111-1111-1111-1111-111111111111\ncreated: 2026-12-06T10:00:00Z\nday: 2026-12-06\n---\n\nsecret"
        let personalURL = try writeOutside(paths, .personal, "2026-12-06.md", text)
        let copyURL = try writeOutside(paths, .knowledge, "copy.md", text)
        let repo = FileNoteRepository(paths: paths)
        var personal = try XCTUnwrap(try repo.all(in: .personal).first)
        _ = try repo.all(in: .knowledge)
        personal.body = "edited"
        try repo.save(personal)
        XCTAssertTrue(try String(contentsOf: personalURL, encoding: .utf8).contains("edited"))
        XCTAssertTrue(try String(contentsOf: copyURL, encoding: .utf8).contains("secret"))
    }

    func testDuplicateIDInOneSpaceGetsOwnID() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nid: 11111111-1111-1111-1111-111111111111\ncreated: 2026-12-06T10:00:00Z\n---\n\ntext"
        _ = try writeOutside(paths, .knowledge, "idea.md", text)
        _ = try writeOutside(paths, .knowledge, "idea copy.md", text)
        let repo = FileNoteRepository(paths: paths)
        let notes = try repo.all(in: .knowledge)
        XCTAssertEqual(Set(notes.map(\.id)).count, 2)
        let again = try FileNoteRepository(paths: paths).all(in: .knowledge)
        XCTAssertEqual(Set(notes.map(\.id)), Set(again.map(\.id)))
    }

    func testMigrationKeepsSimilarEntriesAndIsIdempotentAfterEdits() throws {
        let root = tempRoot()
        let legacyDir = root.appendingPathComponent("entries")
        let legacy = EntryStore(directory: legacyDir)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try legacy.save(DiaryEntry(createdAt: base, body: "Устал. Лёг спать."))
        try legacy.save(DiaryEntry(createdAt: base.addingTimeInterval(60), body: "Устал."))
        let paths = SpacePaths(root: root.appendingPathComponent("new"))
        XCTAssertEqual(try LegacyMigration.migrate(legacyEntries: legacyDir, into: paths), 2)

        let repo = FileNoteRepository(paths: paths)
        var day = try XCTUnwrap(try repo.all(in: .personal).first)
        day.body = day.body.replacingOccurrences(of: "Лёг спать", with: "Лег спать")
        try repo.save(day)
        XCTAssertEqual(try LegacyMigration.migrate(legacyEntries: legacyDir, into: paths), 0)
        let after = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .personal).first)
        XCTAssertEqual(after.body, "Устал. Лег спать.\n\nУстал.")
    }

    func testUserIDAndRawCreatedSurviveLoadAndSave() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nid: 202312061200\ncreated: 2026-01-15\ntitle: x\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "zk.md", text)
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        var onDisk = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(onDisk.contains("id: 202312061200\n"))
        XCTAssertTrue(onDisk.contains("created: 2026-01-15\n"))
        XCTAssertTrue(onDisk.contains("diary-id: \(note.id.uuidString)"))
        note.body = "edited"
        try repo.save(note)
        onDisk = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(onDisk.contains("id: 202312061200\n") && onDisk.contains("created: 2026-01-15\n"))
        XCTAssertFalse(onDisk.contains("created: 2026-12"))
        let again = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first)
        XCTAssertEqual(again.id, note.id)
    }

    private func setCreated(_ url: URL, _ date: Date) throws {
        try FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: url.path)
    }

    func testOriginalKeepsIDWhenFinderCopyExists() throws {
        let paths = SpacePaths(root: tempRoot())
        let original = try writeOutside(paths, .knowledge, "idea.md", "---\ntitle: x\n---\n\nBody")
        try setCreated(original, Date(timeIntervalSince1970: 1_700_000_000))
        // First load gives the original a path-derived id and writes it back.
        let firstID = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first).id
        let copy = paths.notesDirectory(for: .knowledge).appendingPathComponent("idea copy.md")
        try FileManager.default.copyItem(at: original, to: copy)
        try setCreated(copy, Date(timeIntervalSince1970: 1_800_000_000))

        let notes = try FileNoteRepository(paths: paths).all(in: .knowledge)
        XCTAssertEqual(Set(notes.map(\.id)).count, 2)
        XCTAssertTrue(notes.contains { $0.id == firstID })
        let originalText = try String(contentsOf: original, encoding: .utf8)
        XCTAssertTrue(originalText.contains(firstID.uuidString))
        let again = try FileNoteRepository(paths: paths).all(in: .knowledge)
        XCTAssertEqual(Set(again.map(\.id)), Set(notes.map(\.id)))
    }

    func testDayScanForRenamedFileNeverWritesAndRunsOncePerDate() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nday: 2026-12-06\n---\n\nRenamed"
        let renamed = try writeOutside(paths, .personal, "06.12.2026.md", text)
        let repo = FileNoteRepository(paths: paths)
        let found = try repo.day("2026-12-06")
        XCTAssertEqual(found.body, "Renamed")
        XCTAssertEqual(try repo.day("2026-12-06").id, found.id)
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), text, "scan must not write")

        let missing = try repo.day("2026-12-07")
        XCTAssertTrue(missing.body.isEmpty)
        _ = try writeOutside(paths, .personal, "other.md", "---\nday: 2026-12-07\n---\n\nLater")
        XCTAssertTrue(try repo.day("2026-12-07").body.isEmpty, "second call does not rescan")
    }

    func testMigrationMarkerLivesOutsideIndexAndIsWrittenPerDay() throws {
        let root = tempRoot()
        let legacyDir = root.appendingPathComponent("entries")
        let legacy = EntryStore(directory: legacyDir)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try legacy.save(DiaryEntry(createdAt: base, body: "a"))
        try legacy.save(DiaryEntry(createdAt: base.addingTimeInterval(86_400 * 3), body: "b"))
        let paths = SpacePaths(root: root.appendingPathComponent("new"))
        XCTAssertEqual(try LegacyMigration.migrate(legacyEntries: legacyDir, into: paths), 2)
        let marker = paths.directory(for: .personal).appendingPathComponent("migrated-legacy.json")
        let ids = try JSONDecoder().decode([UUID].self, from: Data(contentsOf: marker))
        XCTAssertEqual(ids.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: paths.indexDirectory(for: .personal).appendingPathComponent("migrated-legacy.json").path
        ))
        // Wiping .index does not re-migrate.
        try? FileManager.default.removeItem(at: paths.indexDirectory(for: .personal))
        XCTAssertEqual(try LegacyMigration.migrate(legacyEntries: legacyDir, into: paths), 0)
    }

    func testEditorSaveNeverLandsInFinderCopyKnowledge() throws {
        let paths = SpacePaths(root: tempRoot())
        let original = try writeOutside(paths, .knowledge, "idea.md", "---\ntitle: x\n---\n\nBody")
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        let copy = paths.notesDirectory(for: .knowledge).appendingPathComponent("idea copy.md")
        try FileManager.default.copyItem(at: original, to: copy)
        let copyText = try String(contentsOf: copy, encoding: .utf8)
        try setCreated(copy, Date(timeIntervalSince1970: 1_000_000_000))

        note.body = "edit one"
        try repo.save(note)
        let listed = try repo.all(in: .knowledge)
        XCTAssertEqual(Set(listed.map(\.id)).count, 2)
        XCTAssertTrue(listed.contains { $0.id == note.id && $0.body == "edit one" })
        note.body = "edit two"
        try repo.save(note)
        XCTAssertTrue(try String(contentsOf: original, encoding: .utf8).contains("edit two"))
        let copyAfter = try String(contentsOf: copy, encoding: .utf8)
        XCTAssertTrue(copyAfter.contains("Body") && !copyAfter.contains("edit"))
        XCTAssertFalse(copyText.isEmpty)
    }

    func testEditorSaveNeverLandsInFinderCopyPersonal() throws {
        let paths = SpacePaths(root: tempRoot())
        let repo = FileNoteRepository(paths: paths)
        var today = try repo.day("2026-12-06")
        today.body = "first"
        try repo.save(today)
        let original = paths.notesDirectory(for: .personal).appendingPathComponent("2026-12-06.md")
        let copy = paths.notesDirectory(for: .personal).appendingPathComponent("2026-12-06 copy.md")
        try FileManager.default.copyItem(at: original, to: copy)
        let copyText = try String(contentsOf: copy, encoding: .utf8)
        try setCreated(copy, Date(timeIntervalSince1970: 1_000_000_000))

        var again = try repo.day("2026-12-06")
        XCTAssertEqual(again.id, today.id)
        _ = try repo.all(in: .personal)
        again.body = "typed after copy"
        try repo.save(again)
        XCTAssertTrue(try String(contentsOf: original, encoding: .utf8).contains("typed after copy"))
        let copyAfter = try String(contentsOf: copy, encoding: .utf8)
        XCTAssertTrue(copyAfter.contains("first") && !copyAfter.contains("typed after copy"), copyText)
        XCTAssertEqual(try FileNoteRepository(paths: paths).day("2026-12-06").id, today.id)
    }

    func testOriginalKeepsIDAcrossRestartWhenCopyIsNotFullyParsed() throws {
        let paths = SpacePaths(root: tempRoot())
        let id = "11111111-1111-1111-1111-111111111111"
        let text = "---\nid: \(id)\ncreated: 2026-12-06T10:00:00Z\n---\n\nBody"
        let original = try writeOutside(paths, .knowledge, "idea.md", text)
        _ = try writeOutside(paths, .knowledge, "idea copy.md", "---\n# draft\nstray\nid: \(id)\n---\n\nBody")
        let first = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try first.all(in: .knowledge).first { $0.id.uuidString == id })
        note.body = "edited in app"
        try first.save(note)
        try setCreated(original, Date())

        let second = try FileNoteRepository(paths: paths).all(in: .knowledge)
        XCTAssertEqual(Set(second.map(\.id)).count, 2)
        XCTAssertEqual(second.first { $0.body == "edited in app" }?.id.uuidString, id)
    }

    func testUnparsableCreatedDoesNotJumpAfterSave() throws {
        let paths = SpacePaths(root: tempRoot())
        let url = try writeOutside(paths, .knowledge, "old.md", "---\ncreated: 2026-01-15\n---\n\nBody")
        try setCreated(url, Date(timeIntervalSince1970: 1_700_000_000))
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        let shown = note.created
        note.body = "edited"
        try repo.save(note)
        XCTAssertEqual(try XCTUnwrap(try repo.all(in: .knowledge).first).created, shown)
    }

    func testDayNeverWritesOtherFiles() throws {
        let paths = SpacePaths(root: tempRoot())
        let other = "---\ntitle: no id here\n---\n\nOther day"
        let otherURL = try writeOutside(paths, .personal, "2026-12-05.md", other)
        _ = try writeOutside(paths, .personal, "2026-12-06.md", "---\ntitle: today\n---\n\nToday")
        let today = try FileNoteRepository(paths: paths).day("2026-12-06")
        XCTAssertEqual(today.body, "Today")
        XCTAssertEqual(try String(contentsOf: otherURL, encoding: .utf8), other)
    }

    func testSaveThrowsWhenFileChangedOnDisk() throws {
        let paths = SpacePaths(root: tempRoot())
        let url = try writeOutside(paths, .knowledge, "idea.md", "---\ntitle: x\n---\n\nBody")
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        var external = try String(contentsOf: url, encoding: .utf8)
        external += "\nadded in Obsidian\n"
        try external.write(to: url, atomically: true, encoding: .utf8)

        note.body = "typed in app"
        XCTAssertThrowsError(try repo.save(note)) {
            XCTAssertEqual($0 as? NoteStorageError, .changedOnDisk(url.resolvingSymlinksInPath()))
        }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external, "never overwritten")

        let fresh = try repo.reload(note)
        XCTAssertEqual(fresh.id, note.id)
        XCTAssertTrue(fresh.body.contains("added in Obsidian"))
        var merged = fresh
        merged.body += "\n\ntyped in app"
        XCTAssertNoThrow(try repo.save(merged))
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("typed in app"))
    }

    func testOwnSaveDoesNotCountAsChange() throws {
        let repo = FileNoteRepository(paths: SpacePaths(root: tempRoot()))
        var note = Note(space: .knowledge, kind: .note, body: "one")
        try repo.save(note)
        note.body = "two"
        XCTAssertNoThrow(try repo.save(note))
        note.body = "three"
        XCTAssertNoThrow(try repo.save(note))
    }

    func testReloadKeepsIDAndRefreshesBody() throws {
        let paths = SpacePaths(root: tempRoot())
        let repo = FileNoteRepository(paths: paths)
        let note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "old")
        try repo.save(note)
        let url = paths.notesDirectory(for: .personal).appendingPathComponent("2026-12-06.md")
        try NoteMarkdown.encode(Note(
            id: note.id, space: .personal, kind: .day, created: note.created, day: "2026-12-06", body: "new"
        )).write(to: url, atomically: true, encoding: .utf8)
        let fresh = try repo.reload(note)
        XCTAssertEqual(fresh.id, note.id)
        XCTAssertEqual(fresh.body, "new")
    }

    func testCommentAfterIDDoesNotBreakID() throws {
        let paths = SpacePaths(root: tempRoot())
        let id = "11111111-1111-1111-1111-111111111111"
        let text = "---\nid: \(id)\n# note about this file\ncreated: 2026-12-06T10:00:00Z\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "idea.md", text)
        let note = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first)
        XCTAssertEqual(note.id.uuidString, id)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text, "no rewrite on load")
    }

    func testPreambleAndCommentLinesSurviveSave() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\n# keep me\nid: 11111111-1111-1111-1111-111111111111\n# between\ntitle: x\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "idea.md", text)
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        note.body = "edited"
        try repo.save(note)
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(saved.contains("# keep me\n"))
        XCTAssertTrue(saved.contains("# between\n"))
        XCTAssertTrue(saved.contains("title: x"))
        let again = try XCTUnwrap(try FileNoteRepository(paths: paths).all(in: .knowledge).first)
        XCTAssertEqual(again.id, note.id)
    }

    func testStrayLineBeforeFirstKeySurvivesSave() throws {
        let paths = SpacePaths(root: tempRoot())
        let text = "---\nstray line\ntitle: x\n---\n\nBody"
        let url = try writeOutside(paths, .knowledge, "odd.md", text)
        let repo = FileNoteRepository(paths: paths)
        var note = try XCTUnwrap(try repo.all(in: .knowledge).first)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text, "not rewritten on load")
        note.body = "edited"
        try repo.save(note)
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("stray line\n"))
    }
    // Re-review N4: a background read never writes files.
    func testAllWithoutWriteBackLeavesFilesUntouched() throws {
        let paths = SpacePaths(root: tempRoot())
        let dir = paths.notesDirectory(for: .personal)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("2026-12-07.md")
        let text = "---\ntags: x\n---\n\nNo id yet.\n"
        try text.write(to: url, atomically: true, encoding: .utf8)

        let repo = FileNoteRepository(paths: paths)
        let read = try repo.all(in: .personal, writeBack: false)
        XCTAssertEqual(read.map(\.body), ["No id yet."])
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text)
        XCTAssertEqual(try repo.all(in: .personal, writeBack: false).first?.id, read.first?.id, "the id is stable")
    }
}
