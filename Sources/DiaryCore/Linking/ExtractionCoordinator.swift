import Foundation

/// Runs extraction for changed notes (debounced per note), links the results into the
/// graph of the note's space and keeps `graph.json` and `decisions.json` on disk.
public actor ExtractionCoordinator {
    private let paths: SpacePaths
    private var extractor: EntityExtractor
    private let debounce: Duration
    private var extractorVersion: String
    private var policy: LinkPolicy

    private var graphs: [Space: DiaryGraph] = [:]
    private var pending: [UUID: Task<Void, Never>] = [:]
    private var generations: [UUID: UUID] = [:]
    private var latest: [UUID: Note] = [:]

    public private(set) var onGraphChanged: (@Sendable (Space, DiaryGraph) -> Void)?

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

    /// Switches extraction (e.g. stub → on-device model). Cached results of another
    /// version are ignored, so the next sync re-extracts every note.
    public func setExtractor(_ extractor: EntityExtractor, version: String, policy: LinkPolicy = .createNew) {
        self.extractor = extractor
        extractorVersion = version
        self.policy = policy
    }

    // MARK: - Notes

    /// Schedules extraction for `note`; repeated calls within the debounce window run once.
    public func noteChanged(_ note: Note) {
        latest[note.id] = note
        pending[note.id]?.cancel()
        let generation = UUID()
        generations[note.id] = generation
        let delay = debounce
        pending[note.id] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.runPending(noteID: note.id, generation: generation)
        }
    }

    public func noteDeleted(_ note: Note) {
        pending.removeValue(forKey: note.id)?.cancel()
        generations[note.id] = nil
        latest[note.id] = nil
        var graph = graph(for: note.space)
        Linker.removeNote(note.id, graph: &graph, decisions: decisions(for: note.space))
        try? index(for: note.space).remove(noteID: note.id)
        commit(graph, for: note.space)
    }

    /// Brings the graph of `space` in line with `notes`: links every note (cached
    /// extractions are reused) and drops notes that no longer exist, e.g. deleted in Finder.
    public func sync(_ notes: [Note], in space: Space) async {
        let notes = notes.filter { $0.space == space }
        var linked: [(Note, [ExtractedEntity])] = []
        for note in notes {
            if let entities = await entities(for: note) { linked.append((note, entities)) }
        }

        var graph = graph(for: space)
        let decisions = decisions(for: space)
        for (note, entities) in linked {
            Linker.apply(entities, to: note, graph: &graph, decisions: decisions, policy: policy)
        }
        let present = Set(notes.map(\.id))
        let known = Set(graph.mentions.map(\.noteID))
            .union(graph.unresolvedMentions.map(\.entryID))
            .union(graph.relations.map(\.entryID))
        for gone in known.subtracting(present) {
            Linker.removeNote(gone, graph: &graph, decisions: decisions)
            try? index(for: space).remove(noteID: gone)
        }
        commit(graph, for: space)
    }

    /// Waits until no extraction is scheduled or running.
    public func waitForIdle() async {
        while let task = pending.values.first {
            await task.value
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
        guard generations[noteID] == generation, let note = latest[noteID] else { return }
        let entities = await entities(for: note)
        // A newer edit arrived while extracting: its own run will link the newer text.
        guard generations[noteID] == generation else { return }
        pending[noteID] = nil
        generations[noteID] = nil
        guard let entities else { return }
        var graph = graph(for: note.space)
        Linker.apply(entities, to: note, graph: &graph, decisions: decisions(for: note.space), policy: policy)
        commit(graph, for: note.space)
    }

    private func relink(_ note: Note) async {
        let current = latest[note.id] ?? note
        guard let entities = await entities(for: current) else { return }
        var graph = graph(for: current.space)
        Linker.apply(entities, to: current, graph: &graph, decisions: decisions(for: current.space), policy: policy)
        commit(graph, for: current.space)
    }

    /// Cached entities for the note's current body, or a fresh extraction. Nil if extraction failed.
    private func entities(for note: Note) async -> [ExtractedEntity]? {
        let index = index(for: note.space)
        if let cached = index.cached(for: note) { return cached }
        guard let extracted = try? await extractor.extract(from: note.body, space: note.space) else {
            return nil
        }
        try? index.store(extracted, for: note)
        return extracted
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
