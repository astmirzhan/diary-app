import XCTest
@testable import DiaryCore

/// Counts calls and delegates to `StubExtractor`.
private actor CountingExtractor: EntityExtractor {
    private(set) var calls = 0
    nonisolated func extract(from text: String, space: Space) async throws -> [ExtractedEntity] {
        await increment()
        return try await StubExtractor().extract(from: text, space: space)
    }
    private func increment() { calls += 1 }
}

/// Returns a fixed result per call; `nil` throws `ExtractionError.unreadableOutput`.
private actor ScriptedExtractor: EntityExtractor {
    private var script: [[ExtractedEntity]?]
    private(set) var calls = 0
    init(_ script: [[ExtractedEntity]?]) { self.script = script }
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity] {
        calls += 1
        let next = script.isEmpty ? [] : script.removeFirst()
        guard let next else { throw ExtractionError.unreadableOutput }
        return next
    }
}

private struct BrokenModel: EntityExtractor {
    struct LoadFailed: Error {}
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity] { throw LoadFailed() }
}

final class ExtractionCoordinatorTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("coordinator-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeCoordinator(_ extractor: EntityExtractor) -> ExtractionCoordinator {
        ExtractionCoordinator(paths: SpacePaths(root: root), extractor: extractor, debounce: .milliseconds(30))
    }

    func testDebouncedChangesExtractOnce() async throws {
        let extractor = CountingExtractor()
        let coordinator = makeCoordinator(extractor)
        var note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.noteChanged(note)
        note.body = "Про Канело из"
        await coordinator.noteChanged(note)
        note.body = "Про Канело из Мексики"
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let calls = await extractor.calls
        XCTAssertEqual(calls, 1)
        let names = await coordinator.graph(for: .knowledge).entities.map(\.name)
        XCTAssertEqual(Set(names), ["Канело", "Мексики"])
    }

    func testCachedNoteIsNotReExtracted() async throws {
        let extractor = CountingExtractor()
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело из Мексики")

        let first = makeCoordinator(extractor)
        await first.noteChanged(note)
        await first.waitForIdle()

        let second = makeCoordinator(extractor)
        await second.noteChanged(note)
        await second.waitForIdle()

        let calls = await extractor.calls
        XCTAssertEqual(calls, 1)
    }

    func testGraphIsWrittenPerSpace() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let personal = Note(space: .personal, kind: .day, day: "2026-12-06", body: "Сегодня видел Беку")
        let knowledge = Note(space: .knowledge, kind: .note, body: "Про Канело из Мексики")
        await coordinator.noteChanged(personal)
        await coordinator.noteChanged(knowledge)
        await coordinator.waitForIdle()

        // Reload from disk with a fresh coordinator.
        let reloaded = makeCoordinator(StubExtractor())
        let knowledgeGraph = await reloaded.graph(for: .knowledge)
        let personalGraph = await reloaded.graph(for: .personal)
        XCTAssertFalse(knowledgeGraph.mentions.contains { $0.noteID == personal.id })
        XCTAssertFalse(knowledgeGraph.entities.contains { $0.name == "Беку" })
        XCTAssertTrue(personalGraph.entities.contains { $0.name == "Беку" })
        XCTAssertFalse(personalGraph.mentions.contains { $0.noteID == knowledge.id })
    }

    func testNoteDeletedRemovesItsMentions() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()
        await coordinator.noteDeleted(note)

        let graph = await coordinator.graph(for: .knowledge)
        XCTAssertTrue(graph.mentions.isEmpty)
        XCTAssertTrue(graph.entities.isEmpty)
    }

    func testSyncDropsNotesRemovedOutsideTheApp() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let kept = Note(space: .knowledge, kind: .note, body: "Про Канело")
        let removed = Note(space: .knowledge, kind: .note, body: "Про Тайсона")
        await coordinator.sync([kept, removed], in: .knowledge)
        await coordinator.sync([kept], in: .knowledge)

        let names = await coordinator.graph(for: .knowledge).entities.map(\.name)
        XCTAssertEqual(names, ["Канело"])
    }

    func testUndoneLinkDoesNotReturn() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()
        let firstGraph = await coordinator.graph(for: .knowledge)
        let entity = try XCTUnwrap(firstGraph.entities.first)

        await coordinator.undoLink(entityID: entity.id, note: note)
        var edited = note
        edited.body = "Про Канело снова"
        await coordinator.noteChanged(edited)
        await coordinator.waitForIdle()

        let graph = await coordinator.graph(for: .knowledge)
        XCTAssertFalse(graph.mentions.contains { $0.noteID == note.id })
    }

    func testResolvingSuggestionLinksChosenEntity() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let bekzat = DiaryEntity(name: "Бекзат", kind: .person, aliases: ["Бека"])
        let bekarys = DiaryEntity(name: "Бекарыс", kind: .person, aliases: ["Бека"])
        await coordinator.seed(DiaryGraph(entities: [bekzat, bekarys]), for: .personal)
        let note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "Сегодня с Бека")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let pendingGraph = await coordinator.graph(for: .personal)
        let suggestion = try XCTUnwrap(pendingGraph.unresolvedMentions.first)
        await coordinator.resolve(mentionID: suggestion.id, entityID: bekzat.id, note: note)

        let graph = await coordinator.graph(for: .personal)
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
        XCTAssertTrue(graph.mentions.contains { $0.entityID == bekzat.id && $0.noteID == note.id })
    }

    func testCreatingNewEntityFromSuggestion() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let bekzat = DiaryEntity(name: "Бекзат", kind: .person, aliases: ["Бека"])
        let bekarys = DiaryEntity(name: "Бекарыс", kind: .person, aliases: ["Бека"])
        await coordinator.seed(DiaryGraph(entities: [bekzat, bekarys]), for: .personal)
        let note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "Сегодня с Бека")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let pendingGraph = await coordinator.graph(for: .personal)
        let suggestion = try XCTUnwrap(pendingGraph.unresolvedMentions.first)
        await coordinator.resolve(mentionID: suggestion.id, entityID: nil, note: note)

        let graph = await coordinator.graph(for: .personal)
        let created = try XCTUnwrap(graph.entities.first { $0.name == "Бека" })
        XCTAssertNotEqual(created.id, bekzat.id)
        XCTAssertTrue(graph.mentions.contains { $0.entityID == created.id && $0.noteID == note.id })
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
    }

    func testSwitchingExtractorReExtractsCachedNotes() async throws {
        let first = CountingExtractor()
        let second = CountingExtractor()
        let coordinator = makeCoordinator(first)
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.sync([note], in: .knowledge)
        await coordinator.setExtractor(second, version: "model-1")
        await coordinator.sync([note], in: .knowledge)

        let firstCalls = await first.calls
        let secondCalls = await second.calls
        XCTAssertEqual(firstCalls, 1)
        XCTAssertEqual(secondCalls, 1)
    }
    func testSuggestNewPolicyLinksNothingNewUntilTheUserAsks() async throws {
        let coordinator = ExtractionCoordinator(
            paths: SpacePaths(root: root), extractor: StubExtractor(),
            debounce: .milliseconds(30), policy: .suggestNew
        )
        let note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "Сегодня видел Беку")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let pending = await coordinator.graph(for: .personal)
        XCTAssertTrue(pending.entities.isEmpty)
        let suggestion = try XCTUnwrap(pending.unresolvedMentions.first)
        XCTAssertEqual(suggestion.name, "Беку")

        await coordinator.resolve(mentionID: suggestion.id, entityID: nil, note: note)
        let graph = await coordinator.graph(for: .personal)
        let created = try XCTUnwrap(graph.entities.first { $0.name == "Беку" })
        XCTAssertEqual(created.kind, .person)
        XCTAssertTrue(graph.mentions.contains { $0.entityID == created.id && $0.noteID == note.id })
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
    }

    func testSwitchingToTheModelCreatesEntitiesSilently() async throws {
        let coordinator = ExtractionCoordinator(
            paths: SpacePaths(root: root), extractor: StubExtractor(),
            debounce: .milliseconds(30), policy: .suggestNew
        )
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.sync([note], in: .knowledge)
        await coordinator.setExtractor(StubExtractor(), version: "model-1", policy: .createNew)
        await coordinator.sync([note], in: .knowledge)

        let graph = await coordinator.graph(for: .knowledge)
        XCTAssertEqual(graph.entities.map(\.name), ["Канело"])
        XCTAssertTrue(graph.unresolvedMentions.isEmpty)
    }
    func testUnreadableOutputKeepsMentionsAndIsRetried() async throws {
        let canelo = ExtractedEntity(name: "Канело", surface: "Канело", kind: .person, paragraph: 0)
        let first = ScriptedExtractor([[canelo]])
        let coordinator = makeCoordinator(first)
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.sync([note], in: .knowledge)

        let unreadable = ScriptedExtractor([nil, [canelo]])
        await coordinator.setExtractor(unreadable, version: "model-1")
        await coordinator.sync([note], in: .knowledge)
        var graph = await coordinator.graph(for: .knowledge)
        XCTAssertEqual(graph.entities.map(\.name), ["Канело"], "old mentions stay")
        let index = ExtractionIndex(directory: SpacePaths(root: root).indexDirectory(for: .knowledge),
                                    extractorVersion: "model-1")
        XCTAssertNil(index.cached(for: note), "unreadable output is not cached")

        await coordinator.sync([note], in: .knowledge)
        let calls = await unreadable.calls
        XCTAssertEqual(calls, 2, "the note is retried on the next sync")
        graph = await coordinator.graph(for: .knowledge)
        XCTAssertEqual(graph.mentions.count, 1)
        XCTAssertEqual(index.cached(for: note), [canelo])
    }
    func testModelFailureFallsBackToSuggestionsAndReports() async throws {
        let coordinator = makeCoordinator(BrokenModel())
        let failures = Counter()
        await coordinator.setOnExtractorFailed { failures.increment() }
        let canelo = DiaryEntity(name: "Канело", kind: .person)
        await coordinator.seed(DiaryGraph(entities: [canelo], mentions: [
            Mention(entityID: canelo.id, noteID: UUID(), paragraph: 0)
        ]), for: .knowledge)
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело и Тайсона")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let graph = await coordinator.graph(for: .knowledge)
        XCTAssertTrue(graph.mentions.contains { $0.entityID == canelo.id && $0.noteID == note.id },
                      "exact matches still link")
        XCTAssertEqual(graph.unresolvedMentions.map(\.name), ["Тайсона"], "new names are only suggested")
        XCTAssertFalse(graph.entities.contains { $0.name == "Тайсона" })
        XCTAssertGreaterThanOrEqual(failures.value, 1)
        let index = ExtractionIndex(directory: SpacePaths(root: root).indexDirectory(for: .knowledge),
                                    extractorVersion: "stub-1")
        XCTAssertNil(index.cached(for: note), "fallback results are not cached under the model version")

        // A working model again (Retry) creates entities silently.
        await coordinator.setExtractor(StubExtractor(), version: "model-2", policy: .createNew)
        await coordinator.sync([note], in: .knowledge)
        let fixed = await coordinator.graph(for: .knowledge)
        XCTAssertTrue(fixed.entities.contains { $0.name == "Тайсона" })
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
