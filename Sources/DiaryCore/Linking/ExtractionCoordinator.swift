import Foundation

/// Runs extraction for changed notes (debounced per note), links the results into the
/// graph of the note's space and keeps `graph.json` and `decisions.json` on disk.
///
/// The actor is reentrant: extraction awaits, and saves, deletions and syncs interleave.
/// Two rules keep the graph right:
/// - a debounced run applies only if it is still the newest run for its note;
/// - a sync never touches a note with a scheduled or running run, or one saved or deleted
///   after the sync started.
public actor ExtractionCoordinator {
    private let paths: SpacePaths
    private var extractor: EntityExtractor
    private let debounce: Duration
    private var extractorVersion: String
    private var policy: LinkPolicy

    private var graphs: [Space: DiaryGraph] = [:]
    /// Note id -> generation of its newest debounced run, while that run is scheduled or running.
    private var pendingRuns: [UUID: UUID] = [:]
    /// Note id -> the note that run will read. Cleared when the run completes.
    private var latest: [UUID: Note] = [:]
    /// Every spawned task (debounced runs, sync loops) by token, so `waitForIdle` can await it.
    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Direct `sync`/`relink` calls in progress.
    private var activeCalls = 0
    /// Increases on every save or deletion; `changedAt` holds the value of a note's last one.
    private var changeClock = 0
    private var changedAt: [UUID: Int] = [:]
    /// Spaces with a sync loop running, and the loader to run once it finishes.
    private var syncing: Set<Space> = []
    private var queuedSyncs: [Space: @Sendable () async -> [Note]?] = [:]
    /// Note id -> "<extractor version>/<body hash>" of its last unreadable output. Greedy decoding
    /// is deterministic, so the same body is not generated again in this session.
    private var unreadable: [UUID: String] = [:]

    /// Set when the extractor failed (e.g. the model did not load). Until `setExtractor` is
    /// called again, notes are read by `fallback` and new names are only suggested.
    private var extractorFailed = false
    private let fallback: EntityExtractor = StubExtractor()

    public private(set) var onGraphChanged: (@Sendable (Space, DiaryGraph) -> Void)?
    public private(set) var onExtractorFailed: (@Sendable () -> Void)?

    public init(
        paths: SpacePaths,
        extractor: EntityExtractor,
        debounce: Duration = .seconds(2),
        extractorVersion: String = "stub-1",
        policy: LinkPolicy = .createNew
    ) {
        self.paths = paths
        self.extractor = extractor
        self.debounce = debounce
        self.extractorVersion = extractorVersion
        self.policy = policy
    }

    public func setOnGraphChanged(_ handler: (@Sendable (Space, DiaryGraph) -> Void)?) {
        onGraphChanged = handler
    }

    /// Called once per failure of the extractor (not for unreadable output or cancellation).
    public func setOnExtractorFailed(_ handler: (@Sendable () -> Void)?) {
        onExtractorFailed = handler
    }

    /// Switches extraction (e.g. stub → on-device model). Cached results of another
    /// version are ignored, so the next sync re-extracts every note.
    public func setExtractor(_ extractor: EntityExtractor, version: String, policy: LinkPolicy = .createNew) {
        self.extractor = extractor
        extractorVersion = version
        self.policy = policy
        extractorFailed = false
    }

    // MARK: - Notes

    /// Schedules extraction for `note`; repeated calls within the debounce window run once.
    public func noteChanged(_ note: Note) {
        touch(note.id)
        if let previous = pendingRuns[note.id] { tasks[previous]?.cancel() }
        let generation = UUID()
        pendingRuns[note.id] = generation
        latest[note.id] = note
        let delay = debounce
        tasks[generation] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { await self?.runPending(noteID: note.id, generation: generation) }
            await self?.taskFinished(generation)
        }
    }

    public func noteDeleted(_ note: Note) {
        touch(note.id)
        if let previous = pendingRuns.removeValue(forKey: note.id) { tasks[previous]?.cancel() }
        latest[note.id] = nil
        unreadable[note.id] = nil
        var graph = graph(for: note.space)
        Linker.removeNote(note.id, graph: &graph, decisions: decisions(for: note.space))
        try? index(for: note.space).remove(noteID: note.id)
        commit(graph, for: note.space)
    }

    /// Brings the graph of `space` in line with `notes`: links every note (cached
    /// extractions are reused) and drops notes that no longer exist, e.g. deleted in Finder.
    /// Notes saved, deleted or scheduled for extraction while the sync runs are left alone.
    public func sync(_ notes: [Note], in space: Space) async {
        await sync(notes, in: space, since: changeClock)
    }

    /// `start`: the change clock from before `notes` were read; later saves are left alone.
    private func sync(_ notes: [Note], in space: Space, since start: Int) async {
        activeCalls += 1
        defer {
            activeCalls -= 1
            forgetChangesIfIdle()
        }
        let before = graph(for: space)
        let knownBefore = Self.noteIDs(in: before)
        let notes = notes.filter { $0.space == space }

        var linked: [(Note, Extraction)] = []
        for note in notes where untouched(note.id, since: start) {
            if let extraction = await extraction(for: note) { linked.append((note, extraction)) }
        }

        // Re-read after the awaits: runs and deletions may have changed the graph meanwhile.
        var graph = graph(for: space)
        let decisions = decisions(for: space)
        for (note, extraction) in linked where untouched(note.id, since: start) {
            store(extraction, for: note)
            Linker.apply(extraction.entities, to: note, graph: &graph,
                         decisions: decisions, policy: extraction.policy)
        }
        let present = Set(notes.map(\.id))
        let gone = knownBefore.subtracting(present).filter { untouched($0, since: start) }
        for id in gone {
            Linker.removeNote(id, graph: &graph, decisions: decisions)
            try? index(for: space).remove(noteID: id)
        }
        if graph != self.graph(for: space) { commit(graph, for: space) }
    }

    /// Runs `sync` with the notes `load` returns, at most one at a time per space. A request
    /// while a sync runs is kept (the newest one wins) and runs once after it. `load` runs
    /// off the actor and off the main thread; nil skips the sync.
    public func requestSync(in space: Space, load: @escaping @Sendable () async -> [Note]?) {
        if syncing.contains(space) {
            queuedSyncs[space] = load
            return
        }
        syncing.insert(space)
        let token = UUID()
        tasks[token] = Task { [weak self] in
            var next: (@Sendable () async -> [Note]?)? = load
            while let current = next {
                // Read the clock before loading: a note saved while the folder is read is newer
                // than the list and must not be treated as gone or re-applied from it.
                guard let start = await self?.changeClock else { break }
                if let notes = await current() { await self?.sync(notes, in: space, since: start) }
                next = await self?.nextQueuedSync(for: space)
            }
            await self?.taskFinished(token)
        }
    }

    /// Waits until no extraction, sync or relink is scheduled or running.
    public func waitForIdle() async {
        while true {
            if let task = tasks.values.first {
                await task.value
            } else if activeCalls > 0 {
                try? await Task.sleep(for: .milliseconds(5))
            } else {
                return
            }
        }
    }

    // MARK: - Graph

    public func graph(for space: Space) -> DiaryGraph {
        if let cached = graphs[space] { return cached }
        let url = paths.graphURL(for: space)
        let loaded = (try? Data(contentsOf: url))
            .flatMap { try? JSONDecoder().decode(DiaryGraph.self, from: $0) } ?? DiaryGraph()
        graphs[space] = loaded
        return loaded
    }

    /// Replaces the graph of a space (tests and previews).
    func seed(_ graph: DiaryGraph, for space: Space) {
        commit(graph, for: space)
    }

    // MARK: - Suggestions and undo

    /// Resolves a suggestion to an existing entity, or to a new one when `entityID` is nil.
    public func resolve(mentionID: UUID, entityID: UUID?, note: Note) async {
        var graph = graph(for: note.space)
        guard let mention = graph.unresolvedMentions.first(where: { $0.id == mentionID }) else { return }
        var decisions = decisions(for: note.space)
        if let entityID {
            decisions.resolve(mention.name, to: entityID)
        } else {
            let kind = mention.kind
                ?? graph.entities.first { mention.candidateEntityIDs.contains($0.id) }?.kind
                ?? .concept
            let entity = DiaryEntity(name: mention.name, kind: kind)
            graph.entities.append(entity)
            decisions.resolve(mention.name, to: entity.id)
        }
        graph.unresolvedMentions.removeAll { $0.id == mentionID }
        save(decisions, for: note.space)
        commit(graph, for: note.space)
        await relink(note)
    }

    /// Dismisses a suggestion; the name is not suggested or linked again in this space.
    public func dismiss(mentionID: UUID, note: Note) async {
        var graph = graph(for: note.space)
        guard let mention = graph.unresolvedMentions.first(where: { $0.id == mentionID }) else { return }
        var decisions = decisions(for: note.space)
        decisions.reject(mention.name)
        graph.unresolvedMentions.removeAll { $0.id == mentionID }
        save(decisions, for: note.space)
        commit(graph, for: note.space)
        await relink(note)
    }

    /// Removes a link; it does not come back on re-extraction.
    public func undoLink(entityID: UUID, note: Note) {
        var graph = graph(for: note.space)
        var decisions = decisions(for: note.space)
        Linker.undoLink(entityID: entityID, noteID: note.id, graph: &graph, decisions: &decisions)
        save(decisions, for: note.space)
        commit(graph, for: note.space)
    }

    // MARK: - Private

    private func runPending(noteID: UUID, generation: UUID) async {
        guard pendingRuns[noteID] == generation, let note = latest[noteID] else { return }
        let extraction = await extraction(for: note)
        // A newer edit arrived while extracting: its own run links (and caches) the newer text.
        guard pendingRuns[noteID] == generation else { return }
        pendingRuns[noteID] = nil
        latest[noteID] = nil
        forgetChangesIfIdle()
        guard let extraction else { return }
        store(extraction, for: note)
        var graph = graph(for: note.space)
        Linker.apply(extraction.entities, to: note, graph: &graph,
                     decisions: decisions(for: note.space), policy: extraction.policy)
        commit(graph, for: note.space)
    }

    /// Re-links `note` after a decision changed.
    private func relink(_ note: Note) async {
        activeCalls += 1
        defer { activeCalls -= 1 }
        let start = changeClock
        guard let extraction = await extraction(for: note), untouched(note.id, since: start) else { return }
        store(extraction, for: note)
        var graph = graph(for: note.space)
        Linker.apply(extraction.entities, to: note, graph: &graph,
                     decisions: decisions(for: note.space), policy: extraction.policy)
        commit(graph, for: note.space)
    }

    private func nextQueuedSync(for space: Space) -> (@Sendable () async -> [Note]?)? {
        if let next = queuedSyncs.removeValue(forKey: space) { return next }
        syncing.remove(space)
        forgetChangesIfIdle()
        return nil
    }

    private func taskFinished(_ token: UUID) {
        tasks[token] = nil
    }

    private func touch(_ noteID: UUID) {
        changeClock += 1
        changedAt[noteID] = changeClock
    }

    /// True when the note has no scheduled or running run and was not saved or deleted after `start`.
    private func untouched(_ noteID: UUID, since start: Int) -> Bool {
        pendingRuns[noteID] == nil && (changedAt[noteID] ?? 0) <= start
    }

    /// Change marks only matter to syncs in progress; drop them when none runs.
    private func forgetChangesIfIdle() {
        if activeCalls == 0, syncing.isEmpty { changedAt.removeAll() }
    }

    private static func noteIDs(in graph: DiaryGraph) -> Set<UUID> {
        Set(graph.mentions.map(\.noteID))
            .union(graph.unresolvedMentions.map(\.entryID))
            .union(graph.relations.map(\.entryID))
    }

    /// Result of reading a note: the entities and how new names are linked.
    private struct Extraction {
        var entities: [ExtractedEntity]
        var policy: LinkPolicy
        /// Extractor version to cache a fresh result under; nil for cached or fallback results.
        var cacheVersion: String?
    }

    /// Cached entities for the note's current body, or a fresh extraction. Nil if the output
    /// was unreadable or the run was cancelled: nothing changes and nothing is cached.
    private func extraction(for note: Note) async -> Extraction? {
        if let cached = index(for: note.space).cached(for: note) {
            return Extraction(entities: cached, policy: policy, cacheVersion: nil)
        }
        if !extractorFailed {
            let version = extractorVersion
            let policy = policy
            let attempt = version + "/" + ExtractionIndex.hash(note.body)
            if unreadable[note.id] == attempt { return nil }
            do {
                let extracted = try await extractor.extract(from: note.body, space: note.space)
                unreadable[note.id] = nil
                return Extraction(entities: extracted, policy: policy, cacheVersion: version)
            } catch ExtractionError.unreadableOutput {
                // A cancelled run ends early with partial output; that says nothing about the body.
                if !Task.isCancelled { unreadable[note.id] = attempt }
                return nil
            } catch is CancellationError {
                return nil
            } catch {
                if Task.isCancelled { return nil }
                if !extractorFailed {
                    extractorFailed = true
                    onExtractorFailed?()
                }
            }
        }
        // The model does not work: exact matches only, new names as suggestions, nothing cached.
        guard let entities = try? await fallback.extract(from: note.body, space: note.space)
        else { return nil }
        return Extraction(entities: entities, policy: .suggestNew, cacheVersion: nil)
    }

    /// Caches a fresh result. Called only when the result is applied.
    private func store(_ extraction: Extraction, for note: Note) {
        guard let version = extraction.cacheVersion else { return }
        try? ExtractionIndex(directory: paths.indexDirectory(for: note.space), extractorVersion: version)
            .store(extraction.entities, for: note)
    }

    private func index(for space: Space) -> ExtractionIndex {
        ExtractionIndex(directory: paths.indexDirectory(for: space), extractorVersion: extractorVersion)
    }

    private func decisions(for space: Space) -> Decisions {
        DecisionStore(url: paths.decisionsURL(for: space)).load()
    }

    private func save(_ decisions: Decisions, for space: Space) {
        try? DecisionStore(url: paths.decisionsURL(for: space)).save(decisions)
    }

    private func commit(_ graph: DiaryGraph, for space: Space) {
        graphs[space] = graph
        let url = paths.graphURL(for: space)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder().encode(graph).write(to: url, options: .atomic)
        } catch {
            // The graph is derived data: it is rebuilt from the notes on the next sync.
        }
        onGraphChanged?(space, graph)
    }
}
