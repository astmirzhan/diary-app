import SwiftUI
import DiaryCore

@MainActor
final class AppModel: ObservableObject {
    enum Section: Hashable { case today, notes, graph, search, newNote }

    let repository: NoteRepository
    let coordinator: ExtractionCoordinator?
    @Published var graphs: [Space: DiaryGraph]
    @Published var space: Space = .personal {
        didSet { if space != oldValue { section = space == .personal ? .today : .newNote; selectedNoteID = nil; reload() } }
    }
    @Published var section: Section = .today
    @Published var selectedNoteID: UUID?
    @Published private(set) var notes: [Note] = []
    /// Changes on every "New note" click so the editor starts a fresh draft.
    @Published private(set) var newNoteToken = UUID()
    @Published var errorMessage: String?
    /// The current day ("YYYY-MM-DD"); moves forward at midnight.
    @Published private(set) var todayKey = AppModel.todayKey()
    /// Changes when the Today editor must reload its note from storage.
    @Published private(set) var todayToken = UUID()
    /// The note for `todayKey`; loaded by `loadToday()`, never during a view update.
    @Published private(set) var todayNote: Note?
    /// Changes on app activation: open editors without unsaved changes re-read their note.
    @Published private(set) var diskCheck = UUID()
    private var observers: [NSObjectProtocol] = []
    /// Activation syncs run at most once per 10 s.
    private var activationLimiter = RateLimiter(interval: 10)
    /// Counts saves and re-reads; a background list keeps notes saved after its read started.
    private var listClock = 0
    private var recentSaves: [UUID: (clock: Int, note: Note)] = [:]
    /// Saved notes go to the coordinator in save order, one at a time.
    private var savedNotes: AsyncStream<Note>.Continuation?

    /// Task 7 sets this; called after a note is saved.
    var onNoteSaved: ((Note) -> Void)?
    /// Task 7 injects the real graph view.
    var graphView: (Space) -> AnyView = { _ in
        AnyView(Text("Graph").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity))
    }

    init(repository: NoteRepository, graphs: [Space: DiaryGraph] = [:], coordinator: ExtractionCoordinator? = nil) {
        self.repository = repository
        self.graphs = graphs
        self.coordinator = coordinator
        reload()
        observe()
        if let coordinator { connect(coordinator) }
    }

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.dayChanged() }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshFromDisk() }
        })
    }

    private func connect(_ coordinator: ExtractionCoordinator) {
        // One serial stream per direction, so an older save or graph never arrives last.
        let (saves, saveInput) = AsyncStream.makeStream(of: Note.self)
        savedNotes = saveInput
        Task {
            for await note in saves { await coordinator.noteChanged(note) }
        }
        let (updates, updateInput) = AsyncStream.makeStream(of: (Space, DiaryGraph).self)
        Task { @MainActor [weak self] in
            for await (space, graph) in updates { self?.graphs[space] = graph }
        }
        Task {
            await coordinator.setOnGraphChanged { space, graph in updateInput.yield((space, graph)) }
            for space in Space.allCases {
                let graph = await coordinator.graph(for: space)
                graphs[space] = graph
            }
            // Shares the limiter with the launch activation, so launch syncs once.
            refreshFromDisk()
        }
    }

    /// Picks up notes changed or deleted outside the app (Obsidian, Finder, iCloud). Open editors
    /// re-read their note; the notes are read off the main thread and synced at most once per
    /// space at a time, and not more than once per 10 s unless `force`.
    func refreshFromDisk(force: Bool = false) {
        diskCheck = UUID()
        guard force || activationLimiter.allow() else { return }
        guard let coordinator else {
            reload()
            return
        }
        let store = RepositoryBox(repository: repository)
        for space in Space.allCases {
            let load: @Sendable () async -> [Note]? = { [weak self] in
                guard let start = await self?.listClock else { return nil }
                // Read-only: a write-back here could race a save on the main thread.
                let notes = try? store.readOnlyAll(in: space)
                if let notes { await self?.notesLoaded(notes, in: space, since: start) }
                return notes
            }
            Task { await coordinator.requestSync(in: space, load: load) }
        }
    }

    private func notesLoaded(_ loaded: [Note], in space: Space, since start: Int) {
        let newer = recentSaves.values.filter { $0.clock > start && $0.note.space == space }.map(\.note)
        if space == self.space { notes = NoteList.merge(loaded: loaded, newer: newer) }
        recentSaves = recentSaves.filter { $0.value.note.space != space || $0.value.clock > start }
    }

    private func dayChanged() {
        let key = Self.todayKey()
        guard key != todayKey else { return }
        todayKey = key
        todayNote = nil
        todayToken = UUID()
    }

    var graph: DiaryGraph { graphs[space] ?? DiaryGraph() }

    func reload() {
        do { notes = try repository.all(in: space) } catch { errorMessage = "Could not load notes" }
    }

    static func todayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Loads the note for `todayKey` once per day. Call from `onAppear`, not from a view body.
    func loadToday() {
        if let todayNote, todayNote.day == todayKey { return }
        do {
            todayNote = try repository.day(todayKey)
        } catch {
            let message = (error as? NoteStorageError).map {
                if case .notDownloaded = $0 { return "Today is still downloading from iCloud" }
                return "Could not open today"
            } ?? "Could not open today"
            todayNote = Note(space: .personal, kind: .day, day: todayKey)
            Task { @MainActor [weak self] in self?.errorMessage = message }
        }
    }

    func startNewNote() {
        section = .newNote
        newNoteToken = UUID()
    }

    func newNote() -> Note { Note(space: .knowledge, kind: .note) }

    /// Saves `draft`, whose editor last loaded or saved `base`, and returns the note now stored:
    /// the draft, or a merge when the file changed elsewhere (see `NoteConflicts`).
    /// Nil when saving failed; the error is shown in the main window when `showErrors`.
    func save(_ draft: Note, base: Note, showErrors: Bool = true) -> Note? {
        let isBlank = draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && draft.weight == nil && draft.mood == nil
        if isBlank, base.body.isEmpty, base.weight == nil, base.mood == nil { return draft }
        do {
            let saved = try NoteConflicts.save(draft, base: base, in: repository)
            didSave(saved)
            return saved
        } catch {
            if showErrors {
                if case NoteStorageError.notDownloaded = error {
                    errorMessage = "Still downloading from iCloud"
                } else {
                    errorMessage = "Could not save"
                }
            }
            return nil
        }
    }

    /// The stored version of a note an editor shows without unsaved changes (on activation).
    func diskVersion(of note: Note) -> Note? {
        guard let disk = try? NoteConflicts.diskVersion(of: note, in: repository),
              !NoteConflicts.sameContent(disk, note) else { return nil }
        didLoad(disk)
        return disk
    }

    private func didSave(_ note: Note) {
        didLoad(note)
        onNoteSaved?(note)
        savedNotes?.yield(note)
    }

    /// Keeps Today and the list in step with a note just saved or re-read, without a folder read.
    private func didLoad(_ note: Note) {
        listClock += 1
        recentSaves[note.id] = (listClock, note)
        if note.kind == .day, note.day == todayKey { todayNote = note }
        guard note.space == space else { return }
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            notes[index] = note
        } else {
            notes.append(note)
            notes.sort { $0.created > $1.created }
        }
    }

    /// The note a suggestion or mention belongs to.
    func note(id: UUID, in space: Space) -> Note? {
        if let note = notes.first(where: { $0.id == id }) { return note }
        if todayNote?.id == id { return todayNote }
        return (try? repository.all(in: space))?.first { $0.id == id }
    }

    /// Notes of the current space that mention the entity, with the paragraph as excerpt.
    func mentions(of entity: DiaryEntity) -> [(Note, String)] {
        graph.mentions.filter { $0.entityID == entity.id }.compactMap { m in
            guard let note = notes.first(where: { $0.id == m.noteID }) else { return nil }
            let paragraphs = note.body.components(separatedBy: "\n\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return (note, m.paragraph < paragraphs.count ? paragraphs[m.paragraph] : "")
        }
    }

    func open(_ note: Note) {
        section = .notes
        selectedNoteID = note.id
    }

    func resolve(mentionID: UUID, entityID: UUID?) {
        let space = space
        guard let coordinator, let note = suggestionNote(mentionID) else {
            graphs[space]?.unresolvedMentions.removeAll { $0.id == mentionID }
            return
        }
        Task { await coordinator.resolve(mentionID: mentionID, entityID: entityID, note: note) }
    }

    func dismiss(mentionID: UUID) {
        let space = space
        guard let coordinator, let note = suggestionNote(mentionID) else {
            graphs[space]?.unresolvedMentions.removeAll { $0.id == mentionID }
            return
        }
        Task { await coordinator.dismiss(mentionID: mentionID, note: note) }
    }

    /// Removes the link between an entity and a note; it does not come back.
    func undoLink(entityID: UUID, note: Note) {
        guard let coordinator else { return }
        Task { await coordinator.undoLink(entityID: entityID, note: note) }
    }

    private func suggestionNote(_ mentionID: UUID) -> Note? {
        guard let mention = graph.unresolvedMentions.first(where: { $0.id == mentionID }) else { return nil }
        return note(id: mention.entryID, in: space)
    }

    static func sample() -> AppModel {
        let cal = Calendar.current
        let notes = [
            Note(space: .personal, kind: .day, created: cal.date(byAdding: .day, value: -1, to: Date())!,
                 day: todayKey(cal.date(byAdding: .day, value: -1, to: Date())!),
                 body: "Worked on the app with Beka.", weight: 80, mood: 6),
            Note(space: .knowledge, kind: .note, body: "Канело родом из Мексики."),
            Note(space: .knowledge, kind: .note, created: Date().addingTimeInterval(-3600),
                 body: "Кокаин производят в Колумбии.")
        ]
        return AppModel(repository: InMemoryNoteRepository(notes: notes), graphs: [.personal: DiaryGraph(), .knowledge: DiaryGraph()])
    }
}

/// Lets the notes be read off the main thread. `FileNoteRepository` guards its state with a lock.
private struct RepositoryBox: @unchecked Sendable {
    let repository: NoteRepository

    /// Never writes files (see `FileNoteRepository.all(in:writeBack:)`).
    func readOnlyAll(in space: Space) throws -> [Note] {
        if let files = repository as? FileNoteRepository { return try files.all(in: space, writeBack: false) }
        return try repository.all(in: space)
    }
}
