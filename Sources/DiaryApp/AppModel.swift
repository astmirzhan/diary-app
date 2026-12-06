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
    private var cachedToday: Note?
    private var observers: [NSObjectProtocol] = []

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
        Task {
            await coordinator.setOnGraphChanged { space, graph in
                Task { @MainActor [weak self] in self?.graphs[space] = graph }
            }
            for space in Space.allCases {
                let graph = await coordinator.graph(for: space)
                graphs[space] = graph
            }
            refreshFromDisk()
        }
    }

    /// Picks up notes changed or deleted outside the app (Obsidian, Finder, iCloud).
    func refreshFromDisk() {
        reload()
        guard let coordinator else { return }
        for space in Space.allCases {
            guard let notes = try? repository.all(in: space) else { continue }
            Task { await coordinator.sync(notes, in: space) }
        }
    }

    private func dayChanged() {
        let key = Self.todayKey()
        guard key != todayKey else { return }
        todayKey = key
        cachedToday = nil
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

    /// The note for `todayKey`, loaded once per day and reload.
    func today() -> Note {
        if let cachedToday, cachedToday.day == todayKey { return cachedToday }
        do {
            let note = try repository.day(todayKey)
            cachedToday = note
            return note
        } catch NoteStorageError.notDownloaded {
            errorMessage = "Today is still downloading from iCloud"
        } catch {
            errorMessage = "Could not open today"
        }
        return Note(space: .personal, kind: .day, day: todayKey)
    }

    func startNewNote() {
        section = .newNote
        newNoteToken = UUID()
    }

    func newNote() -> Note { Note(space: .knowledge, kind: .note) }

    /// Returns false only when saving failed.
    @discardableResult
    func noteChanged(_ note: Note) -> Bool {
        let known = note.space == space ? notes : ((try? repository.all(in: note.space)) ?? [])
        let exists = known.contains { $0.id == note.id }
        if !exists, note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           note.weight == nil, note.mood == nil { return true }
        do {
            try repository.save(note)
            if note.kind == .day, note.day == todayKey { cachedToday = note }
            saved(note)
            return true
        } catch NoteStorageError.wouldOverwrite where note.kind == .day {
            // The day file appeared after Today was opened (iCloud, another window):
            // merge what was typed into it instead of overwriting it.
            return mergeIntoExistingDay(note)
        } catch {
            errorMessage = "Could not save"
            return false
        }
    }

    private func mergeIntoExistingDay(_ note: Note) -> Bool {
        guard let day = note.day, var existing = try? repository.day(day) else {
            errorMessage = "Could not save"
            return false
        }
        let typed = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, !existing.body.contains(typed) {
            existing.body = existing.body.isEmpty ? typed : existing.body + "\n\n" + typed
        }
        existing.weight = note.weight ?? existing.weight
        existing.mood = note.mood ?? existing.mood
        do {
            try repository.save(existing)
        } catch {
            errorMessage = "Could not save"
            return false
        }
        if day == todayKey {
            cachedToday = existing
            todayToken = UUID()
        }
        saved(existing)
        return true
    }

    private func saved(_ note: Note) {
        reload()
        onNoteSaved?(note)
        if let coordinator { Task { await coordinator.noteChanged(note) } }
    }

    /// The note a suggestion or mention belongs to.
    func note(id: UUID, in space: Space) -> Note? {
        if let note = notes.first(where: { $0.id == id }) { return note }
        if cachedToday?.id == id { return cachedToday }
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
