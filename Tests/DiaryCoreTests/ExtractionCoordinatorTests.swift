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

/// A door tests open by hand. `enter()` blocks until `open()`.
private actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var entered = 0

    func enter() async {
        entered += 1
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

/// Stub extraction, but notes containing "медленно" wait at the gate first.
private struct GatedExtractor: EntityExtractor {
    let gate: Gate
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity] {
        if text.contains("медленно") { await gate.enter() }
        return try await StubExtractor().extract(from: text, space: space)
    }
}

private func eventually(
    _ condition: @escaping () async -> Bool, file: StaticString = #filePath, line: UInt = #line
) async {
    for _ in 0..<200 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    XCTFail("condition not met in time", file: file, line: line)
}

/// Like MLX: the first run, once cancelled, ends early with partial output (unreadable).
private actor CancelledThenReadable: EntityExtractor {
    private(set) var calls = 0
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity] {
        calls += 1
        if calls == 1 {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            throw ExtractionError.unreadableOutput
        }
        return try await StubExtractor().extract(from: text, space: space)
    }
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
    func testUnreadableOutputKeepsMentionsAndIsRetriedOnlyAfterAChange() async throws {
        let canelo = ExtractedEntity(name: "Канело", surface: "Канело", kind: .person, paragraph: 0)
        let first = ScriptedExtractor([[canelo]])
        let coordinator = makeCoordinator(first)
        var note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.sync([note], in: .knowledge)

        let unreadable = ScriptedExtractor([nil, [canelo]])
        await coordinator.setExtractor(unreadable, version: "model-1")
        await coordinator.sync([note], in: .knowledge)
        var graph = await coordinator.graph(for: .knowledge)
        XCTAssertEqual(graph.entities.map(\.name), ["Канело"], "old mentions stay")
        let index = ExtractionIndex(directory: SpacePaths(root: root).indexDirectory(for: .knowledge),
                                    extractorVersion: "model-1")
        XCTAssertNil(index.cached(for: note), "unreadable output is not cached")

        // N6: same body, same version: not generated again this session.
        await coordinator.sync([note], in: .knowledge)
        var calls = await unreadable.calls
        XCTAssertEqual(calls, 1)

        // A changed body is tried again.
        note.body = "Про Канело снова"
        await coordinator.sync([note], in: .knowledge)
        calls = await unreadable.calls
        XCTAssertEqual(calls, 2)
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

extension ExtractionCoordinatorTests {
    private func names(_ coordinator: ExtractionCoordinator, note: Note) async -> Set<String> {
        let graph = await coordinator.graph(for: note.space)
        let ids = Set(graph.mentions.filter { $0.noteID == note.id }.map(\.entityID))
        return Set(graph.entities.filter { ids.contains($0.id) }.map(\.name))
    }

    // I1: a note saved while a long sync runs is not treated as deleted.
    func testSyncKeepsNotesSavedDuringIt() async throws {
        let gate = Gate()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        let slow = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        let sync = Task { await coordinator.sync([slow], in: .knowledge) }
        await eventually { await gate.entered == 1 }

        let captured = Note(space: .knowledge, kind: .note, body: "Про Тайсона")
        await coordinator.noteChanged(captured)
        await eventually { await self.names(coordinator, note: captured) == ["Тайсона"] }

        await gate.open()
        await sync.value
        let capturedNames = await names(coordinator, note: captured)
        XCTAssertEqual(capturedNames, ["Тайсона"])
        let index = ExtractionIndex(directory: SpacePaths(root: root).indexDirectory(for: .knowledge),
                                    extractorVersion: "stub-1")
        XCTAssertNotNil(index.cached(for: captured), "its sidecar is kept")
        let slowNames = await names(coordinator, note: slow)
        XCTAssertEqual(slowNames, ["Канело"])
    }

    // I1: a sync does not apply the old text of a note edited while it ran.
    func testSyncDoesNotReapplyTextEditedDuringIt() async throws {
        let gate = Gate()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        let slow = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        var edited = Note(space: .knowledge, kind: .note, body: "Про Мексику")
        await coordinator.sync([edited], in: .knowledge)

        let sync = Task { await coordinator.sync([slow, edited], in: .knowledge) }
        await eventually { await gate.entered == 1 }
        edited.body = "Про Тайсона"
        await coordinator.noteChanged(edited)
        await eventually { await self.names(coordinator, note: edited) == ["Тайсона"] }

        await gate.open()
        await sync.value
        let editedNames = await names(coordinator, note: edited)
        XCTAssertEqual(editedNames, ["Тайсона"])
    }

    // I1: a note deleted while a sync runs stays deleted.
    func testSyncDoesNotRestoreNoteDeletedDuringIt() async throws {
        let gate = Gate()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        let slow = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        let deleted = Note(space: .knowledge, kind: .note, body: "Про Тайсона")
        await coordinator.sync([deleted], in: .knowledge)

        let sync = Task { await coordinator.sync([slow, deleted], in: .knowledge) }
        await eventually { await gate.entered == 1 }
        await coordinator.noteDeleted(deleted)
        await gate.open()
        await sync.value
        let deletedNames = await names(coordinator, note: deleted)
        XCTAssertEqual(deletedNames, [])
    }

    // I2: at most one sync per space; requests during a sync run once after it.
    func testSyncRequestsAreCoalesced() async throws {
        let gate = Gate()
        let loads = Counter()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        let slow = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        let load: @Sendable () async -> [Note]? = { loads.increment(); return [slow] }
        await coordinator.requestSync(in: .knowledge, load: load)
        await eventually { await gate.entered == 1 }
        for _ in 0..<3 { await coordinator.requestSync(in: .knowledge, load: load) }
        XCTAssertEqual(loads.value, 1)

        await gate.open()
        await coordinator.waitForIdle()
        XCTAssertEqual(loads.value, 2)
        let slowNames = await names(coordinator, note: slow)
        XCTAssertEqual(slowNames, ["Канело"])
    }

    // I2: a sync that changes nothing does not rewrite graph.json.
    func testSyncWithoutChangesDoesNotCommit() async throws {
        let commits = Counter()
        let coordinator = makeCoordinator(StubExtractor())
        let note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.sync([note], in: .knowledge)
        await coordinator.setOnGraphChanged { _, _ in commits.increment() }
        await coordinator.sync([note], in: .knowledge)
        XCTAssertEqual(commits.value, 0)
    }

    // M1: resolving a suggestion links the note it is given, not an older in-app version.
    func testResolveUsesTheGivenNote() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let bekzat = DiaryEntity(name: "Бекзат", kind: .person, aliases: ["Бека"])
        let bekarys = DiaryEntity(name: "Бекарыс", kind: .person, aliases: ["Бека"])
        await coordinator.seed(DiaryGraph(entities: [bekzat, bekarys]), for: .personal)
        var note = Note(space: .personal, kind: .day, day: "2026-12-06", body: "Сегодня с Бека и Канело")
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        note.body = "Сегодня с Бека"  // edited outside the app
        await coordinator.sync([note], in: .personal)
        let afterSync = await coordinator.graph(for: .personal)
        let suggestion = try XCTUnwrap(afterSync.unresolvedMentions.first)
        await coordinator.resolve(mentionID: suggestion.id, entityID: bekzat.id, note: note)

        let linked = await names(coordinator, note: note)
        XCTAssertEqual(linked, ["Бекзат"])
    }

    // M2: a superseded run does not overwrite the sidecar of the newer text.
    func testSupersededRunDoesNotStoreItsResult() async throws {
        let gate = Gate()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        var note = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        await coordinator.noteChanged(note)
        await eventually { await gate.entered == 1 }
        note.body = "Про Тайсона"
        await coordinator.noteChanged(note)
        await eventually { await self.names(coordinator, note: note) == ["Тайсона"] }

        await gate.open()
        await coordinator.waitForIdle()
        try await Task.sleep(for: .milliseconds(50))
        let index = ExtractionIndex(directory: SpacePaths(root: root).indexDirectory(for: .knowledge),
                                    extractorVersion: "stub-1")
        XCTAssertNotNil(index.cached(for: note))
        let current = await names(coordinator, note: note)
        XCTAssertEqual(current, ["Тайсона"])
    }

    // M3: waitForIdle also waits for a running sync.
    func testWaitForIdleWaitsForSync() async throws {
        let gate = Gate()
        let coordinator = makeCoordinator(GatedExtractor(gate: gate))
        let slow = Note(space: .knowledge, kind: .note, body: "Про Канело медленно")
        let sync = Task { await coordinator.sync([slow], in: .knowledge) }
        await eventually { await gate.entered == 1 }
        let idle = Counter()
        let waiter = Task { await coordinator.waitForIdle(); idle.increment() }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(idle.value, 0)
        await gate.open()
        await waiter.value
        XCTAssertEqual(idle.value, 1)
        let slowNames = await names(coordinator, note: slow)
        XCTAssertEqual(slowNames, ["Канело"])
        await sync.value
    }
}

extension ExtractionCoordinatorTests {
    // N3: a note saved while the folder is read is not dropped by the sync that follows.
    func testNoteSavedDuringLoadIsNotDroppedBySync() async throws {
        let coordinator = makeCoordinator(StubExtractor())
        let gate = Gate()
        let old = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.requestSync(in: .knowledge) { await gate.enter(); return [old] }
        await eventually { await gate.entered == 1 }

        let captured = Note(space: .knowledge, kind: .note, body: "Про Тайсона")
        await coordinator.noteChanged(captured)
        await eventually { await self.names(coordinator, note: captured) == ["Тайсона"] }

        await gate.open()
        await coordinator.waitForIdle()
        let capturedNames = await names(coordinator, note: captured)
        XCTAssertEqual(capturedNames, ["Тайсона"])
    }
}

extension ExtractionCoordinatorTests {
    // R1: a run cancelled by a save of the same body does not block that body.
    func testCancelledRunDoesNotBlockSameBody() async throws {
        let extractor = CancelledThenReadable()
        let coordinator = makeCoordinator(extractor)
        var note = Note(space: .knowledge, kind: .note, body: "Про Канело")
        await coordinator.noteChanged(note)
        await eventually { await extractor.calls == 1 }
        note.extraFrontMatter = ["mood": "7"]  // same body, another save
        await coordinator.noteChanged(note)
        await coordinator.waitForIdle()

        let calls = await extractor.calls
        XCTAssertEqual(calls, 2)
        let linked = await names(coordinator, note: note)
        XCTAssertEqual(linked, ["Канело"])
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
