import XCTest
@testable import DiaryCore

final class LinkingTests: XCTestCase {
    private let note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "text")

    private func extracted(_ name: String, surface: String? = nil,
                           kind: EntityKind = .person, paragraph: Int = 0) -> ExtractedEntity {
        ExtractedEntity(name: name, surface: surface ?? name, kind: kind, paragraph: paragraph)
    }

    func testNewEntityIsCreatedSilently() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: Decisions())
        XCTAssertEqual(graph.entities.map(\.name), ["Бека"])
        XCTAssertEqual(graph.mentions.count, 1)
        XCTAssertEqual(graph.mentions[0].noteID, note.id)
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
    }

    func testAmbiguousNameBecomesSuggestion() {
        let a = DiaryEntity(name: "Бекзат", kind: .person, aliases: ["Бека"])
        let b = DiaryEntity(name: "Бекарыс", kind: .person, aliases: ["Бека"])
        var graph = DiaryGraph(entities: [a, b])
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: Decisions())
        XCTAssertEqual(graph.unresolvedMentions.count, 1)
        XCTAssertEqual(Set(graph.unresolvedMentions[0].candidateEntityIDs), [a.id, b.id])
        XCTAssertEqual(graph.unresolvedMentions[0].entryID, note.id)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertEqual(graph.entities.count, 2, "candidates are not dropped as orphans")
    }

    func testAliasMatchIsCaseAndFormInsensitive() {
        let mexico = DiaryEntity(name: "Мексика", kind: .place)
        var graph = DiaryGraph(entities: [mexico])
        var decisions = Decisions()
        decisions.resolve("в Мексике", to: mexico.id)
        Linker.apply(
            [extracted("Мексика", surface: "В МЕКСИКЕ", kind: .place)],
            to: note, graph: &graph, decisions: decisions
        )
        XCTAssertEqual(graph.entities.count, 1)
        XCTAssertEqual(graph.mentions.map(\.entityID), [mexico.id])

        // Same surface form is learned as an alias after the first link.
        var other = DiaryGraph(entities: [mexico])
        Linker.apply(
            [extracted("Мексика", surface: "в Мексике", kind: .place)],
            to: note, graph: &other, decisions: Decisions()
        )
        XCTAssertEqual(other.entities[0].aliases, ["в Мексике"])
        let second = Note(space: .personal, kind: .day, day: "2026-12-07", body: "x")
        Linker.apply(
            [extracted("мексике", surface: "в мексике", kind: .place)],
            to: second, graph: &other, decisions: Decisions()
        )
        XCTAssertEqual(other.entities.count, 1)
        XCTAssertEqual(other.mentions.count, 2)
    }

    func testReapplyDropsStaleMentions() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бека"), extracted("K7", kind: .project)],
                     to: note, graph: &graph, decisions: Decisions())
        XCTAssertEqual(graph.mentions.count, 2)
        Linker.apply([extracted("K7", kind: .project)],
                     to: note, graph: &graph, decisions: Decisions())
        XCTAssertEqual(graph.mentions.count, 1)
        XCTAssertEqual(graph.entities.map(\.name), ["K7"])
    }

    func testRejectedNameIsNeverRelinked() {
        var graph = DiaryGraph()
        var decisions = Decisions()
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: decisions)
        let id = graph.entities[0].id
        Linker.undoLink(entityID: id, noteID: note.id, graph: &graph, decisions: &decisions)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertTrue(decisions.rejected.contains("бека"))
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: decisions)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertTrue(graph.entities.isEmpty)
    }

    func testOrphanEntityIsRemoved() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: Decisions())
        Linker.apply([], to: note, graph: &graph, decisions: Decisions())
        XCTAssertTrue(graph.entities.isEmpty)
        XCTAssertTrue(graph.mentions.isEmpty)
    }

    func testIndexInvalidatesOnBodyChange() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("diary-index-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let index = ExtractionIndex(directory: dir)
        var n = note
        XCTAssertNil(index.cached(for: n))
        let items = [extracted("Бека")]
        try index.store(items, for: n)
        XCTAssertEqual(index.cached(for: n), items)
        n.body = "changed"
        XCTAssertNil(index.cached(for: n))
        try index.remove(noteID: n.id)
        XCTAssertNil(index.cached(for: note))
    }

    func testDecisionsSurviveNoteDeletion() throws {
        var graph = DiaryGraph()
        var decisions = Decisions()
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: decisions)
        Linker.undoLink(entityID: graph.entities[0].id, noteID: note.id,
                        graph: &graph, decisions: &decisions)
        decisions.resolve("в Мексике", to: UUID())
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("decisions-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = DecisionStore(url: url)
        try store.save(decisions)

        Linker.removeNote(note.id, graph: &graph)
        XCTAssertEqual(store.load(), decisions)
        XCTAssertEqual(DecisionStore(url: url.appendingPathExtension("missing")).load(), Decisions())
    }

    func testRemoveNoteDropsItsMentions() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: Decisions())
        Linker.removeNote(note.id, graph: &graph)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertTrue(graph.entities.isEmpty)
    }

    func testUndoThroughResolvedAliasIsNeverRelinked() {
        let bekzat = DiaryEntity(name: "Бекзат", kind: .person)
        var graph = DiaryGraph(entities: [bekzat])
        var decisions = Decisions()
        decisions.resolve("Бека", to: bekzat.id)
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: decisions)
        XCTAssertEqual(graph.mentions.count, 1)
        Linker.undoLink(entityID: bekzat.id, noteID: note.id, graph: &graph, decisions: &decisions)
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: decisions)
        XCTAssertTrue(graph.mentions.isEmpty)
    }

    func testUndoThroughLearnedAliasIsNeverRelinked() {
        var graph = DiaryGraph()
        var decisions = Decisions()
        Linker.apply([extracted("Мексика", kind: .place)], to: note, graph: &graph, decisions: decisions)
        let second = Note(space: .personal, kind: .day, day: "2026-12-07", body: "x")
        Linker.apply(
            [extracted("Мексика", surface: "мексиканский", kind: .place)],
            to: second, graph: &graph, decisions: decisions
        )
        Linker.undoLink(entityID: graph.entities[0].id, noteID: second.id,
                        graph: &graph, decisions: &decisions)
        Linker.apply(
            [extracted("мексиканский", kind: .place)],
            to: second, graph: &graph, decisions: decisions
        )
        XCTAssertFalse(graph.mentions.contains { $0.noteID == second.id })
    }

    func testCorruptDecisionsAreMovedAsideNotWiped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("decisions.json")
        try "{ not json".write(to: url, atomically: true, encoding: .utf8)
        let store = DecisionStore(url: url)
        XCTAssertEqual(store.load(), Decisions())
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("decisions.corrupt-") })
    }

    func testPartialDecisionsFileKeepsWhatItHas() throws {
        let id = UUID()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("p-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try "{\"aliases\":{\"бека\":\"\(id.uuidString)\"}}".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(DecisionStore(url: url).load().aliases["бека"], id)
    }

    func testAliasTargetSurvivesWhenItsLastNoteIsRemoved() {
        var graph = DiaryGraph()
        var decisions = Decisions()
        Linker.apply([extracted("Бекзат")], to: note, graph: &graph, decisions: decisions)
        let id = graph.entities[0].id
        decisions.resolve("Бека", to: id)
        Linker.removeNote(note.id, graph: &graph, decisions: decisions)
        XCTAssertEqual(graph.entities.map(\.id), [id])
        // The next "Бека" still lands on the same entity.
        let other = Note(space: .personal, kind: .day, day: "2026-12-07", body: "x")
        Linker.apply([extracted("Бека")], to: other, graph: &graph, decisions: decisions)
        XCTAssertEqual(graph.mentions.map(\.entityID), [id])
        XCTAssertEqual(graph.entities.count, 1)
    }

    func testReapplyDropsStaleRelations() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бека"), extracted("K7", kind: .project)],
                     to: note, graph: &graph, decisions: Decisions())
        graph.relations.append(DiaryRelation(
            sourceEntityID: graph.entities[0].id, targetEntityID: graph.entities[1].id, entryID: note.id
        ))
        Linker.apply([extracted("Бека")], to: note, graph: &graph, decisions: Decisions())
        XCTAssertTrue(graph.relations.isEmpty)
    }

    func testIndexInvalidatesOnExtractorVersionChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("idx-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try ExtractionIndex(directory: dir, extractorVersion: "a").store([extracted("Бека")], for: note)
        XCTAssertNotNil(ExtractionIndex(directory: dir, extractorVersion: "a").cached(for: note))
        XCTAssertNil(ExtractionIndex(directory: dir, extractorVersion: "b").cached(for: note))
    }

    func testTwoCorruptLoadsInOneSecondDoNotCollide() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dec2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("decisions.json")
        for _ in 0..<2 {
            try "{ bad".write(to: url, atomically: true, encoding: .utf8)
            _ = DecisionStore(url: url).load()
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files.filter { $0.hasPrefix("decisions.corrupt-") }.count, 2)
        XCTAssertNoThrow(try DecisionStore(url: url).save(Decisions()))
    }

    func testSaveWithoutLoadNeverOverwritesCorruptDecisions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dec3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("decisions.json")
        try "{ bad".write(to: url, atomically: true, encoding: .utf8)
        var decisions = Decisions()
        decisions.reject("x")
        try DecisionStore(url: url).save(decisions)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let aside = try XCTUnwrap(files.first { $0.hasPrefix("decisions.corrupt-") })
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(aside), encoding: .utf8), "{ bad")
        XCTAssertEqual(DecisionStore(url: url).load(), decisions)
    }

    func testSaveWithoutLoadThrowsOnUnreadableDecisions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dec4-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("decisions.json")
        try "{}".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            try? FileManager.default.removeItem(at: dir)
        }
        XCTAssertThrowsError(try DecisionStore(url: url).save(Decisions()))
    }
    // MARK: - Link policies (I6) and cross-kind matching (M10)

    func testExactNameMatchesAcrossKinds() {
        let ayeka = DiaryEntity(name: "Ayeka", kind: .topic)
        var graph = DiaryGraph(entities: [ayeka])
        Linker.apply([extracted("Ayeka", kind: .project)], to: note, graph: &graph, decisions: Decisions())
        XCTAssertEqual(graph.entities.map(\.id), [ayeka.id])
        XCTAssertEqual(graph.mentions.map(\.entityID), [ayeka.id])
    }

    func testSameNameInSeveralKindsBecomesSuggestion() {
        let topic = DiaryEntity(name: "Ayeka", kind: .topic)
        let project = DiaryEntity(name: "Ayeka", kind: .project)
        var graph = DiaryGraph(entities: [topic, project])
        Linker.apply([extracted("Ayeka", kind: .project)], to: note, graph: &graph, decisions: Decisions())
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertEqual(graph.unresolvedMentions.count, 1)
        XCTAssertEqual(Set(graph.unresolvedMentions.first?.candidateEntityIDs ?? []), [topic.id, project.id])
    }

    func testSuggestNewPolicyTurnsUnknownNameIntoSuggestion() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бекой")], to: note, graph: &graph, decisions: Decisions(), policy: .suggestNew)
        XCTAssertTrue(graph.entities.isEmpty)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertEqual(graph.unresolvedMentions.count, 1)
        XCTAssertEqual(graph.unresolvedMentions.first?.name, "Бекой")
        XCTAssertEqual(graph.unresolvedMentions.first?.candidateEntityIDs, [])
        XCTAssertEqual(graph.unresolvedMentions.first?.kind, .person)
    }

    func testSuggestNewPolicyStillLinksExactAndAliasMatches() {
        let beka = DiaryEntity(name: "Бека", kind: .person, aliases: ["Бекой"])
        let mexico = DiaryEntity(name: "Мексика", kind: .place)
        var graph = DiaryGraph(entities: [beka, mexico])
        var decisions = Decisions()
        decisions.resolve("Мексике", to: mexico.id)
        Linker.apply(
            [extracted("Бекой"), extracted("Мексике", kind: .concept)],
            to: note, graph: &graph, decisions: decisions, policy: .suggestNew
        )
        XCTAssertEqual(Set(graph.mentions.map(\.entityID)), [beka.id, mexico.id])
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
    }

    func testSuggestNewPolicyDoesNotRepeatSuggestion() {
        var graph = DiaryGraph()
        Linker.apply([extracted("Бекой"), extracted("бекой", paragraph: 1)],
                     to: note, graph: &graph, decisions: Decisions(), policy: .suggestNew)
        XCTAssertEqual(graph.unresolvedMentions.count, 1)
    }

    func testSuggestionsWithoutKindStillDecode() throws {
        let json = #"{"id":"\#(UUID().uuidString)","entryID":"\#(UUID().uuidString)","name":"x","candidateEntityIDs":[]}"#
        let mention = try JSONDecoder().decode(UnresolvedMention.self, from: Data(json.utf8))
        XCTAssertNil(mention.kind)
    }
    func testReapplyKeepsSuggestionIDs() {
        let a = DiaryEntity(name: "Бекзат", kind: .person, aliases: ["Бека"])
        let b = DiaryEntity(name: "Бекарыс", kind: .person, aliases: ["Бека"])
        var graph = DiaryGraph(entities: [a, b])
        Linker.apply([extracted("Бека"), extracted("Тайсон")], to: note, graph: &graph,
                     decisions: Decisions(), policy: .suggestNew)
        let first = graph
        Linker.apply([extracted("Бека"), extracted("Тайсон")], to: note, graph: &graph,
                     decisions: Decisions(), policy: .suggestNew)
        XCTAssertEqual(graph, first)
    }
}
