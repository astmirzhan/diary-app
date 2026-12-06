import SwiftUI
import DiaryCore

@MainActor
final class AppModel: ObservableObject {
    enum Section: Hashable { case today, notes, graph, search, newNote }

    let repository: NoteRepository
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

    /// Task 7 sets this; called after a note is saved.
    var onNoteSaved: ((Note) -> Void)?
    /// Task 7 injects the real graph view.
    var graphView: (Space) -> AnyView = { _ in
        AnyView(Text("Graph").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity))
    }

    init(repository: NoteRepository, graphs: [Space: DiaryGraph]) {
        self.repository = repository
        self.graphs = graphs
        reload()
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

    func today() -> Note {
        (try? repository.day(Self.todayKey())) ?? Note(space: .personal, kind: .day, day: Self.todayKey())
    }

    func startNewNote() {
        section = .newNote
        newNoteToken = UUID()
    }

    func newNote() -> Note { Note(space: .knowledge, kind: .note) }

    /// Returns false only when saving failed.
    @discardableResult
    func noteChanged(_ note: Note) -> Bool {
        let exists = ((try? repository.all(in: note.space)) ?? []).contains { $0.id == note.id }
        if !exists, note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           note.weight == nil, note.mood == nil { return true }
        do {
            try repository.save(note)
            reload()
            onNoteSaved?(note)
            return true
        } catch {
            errorMessage = "Could not save"
            return false
        }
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
        // Real resolution is wired by the lead in Task 7; the suggestion is only removed here.
        graphs[space]?.unresolvedMentions.removeAll { $0.id == mentionID }
    }

    func dismiss(mentionID: UUID) {
        graphs[space]?.unresolvedMentions.removeAll { $0.id == mentionID }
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
