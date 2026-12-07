import Foundation

public protocol NoteRepository: AnyObject {
    /// All notes of a space, newest first.
    func all(in space: Space) throws -> [Note]
    /// The Personal day note for `date` ("YYYY-MM-DD"): the stored one or a new unsaved one.
    func day(_ date: String) throws -> Note
    func save(_ note: Note) throws
    func delete(_ note: Note) throws
    /// Re-reads the note's stored version (same id).
    func reload(_ note: Note) throws -> Note
}

/// Repository kept in memory, for UI previews and tests.
public final class InMemoryNoteRepository: NoteRepository {
    private var notes: [UUID: Note]

    public init(notes: [Note] = []) {
        self.notes = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
    }

    public func all(in space: Space) throws -> [Note] {
        notes.values
            .filter { $0.space == space }
            .sorted { $0.created > $1.created }
    }

    public func day(_ date: String) throws -> Note {
        if let existing = notes.values.first(where: {
            $0.space == .personal && $0.kind == .day && $0.day == date
        }) {
            return existing
        }
        return Note(space: .personal, kind: .day, day: date)
    }

    public func save(_ note: Note) throws {
        notes[note.id] = note
    }

    public func delete(_ note: Note) throws {
        notes[note.id] = nil
    }

    public func reload(_ note: Note) throws -> Note {
        guard let stored = notes[note.id] else { throw NoteStorageError.unreadable(URL(fileURLWithPath: "/")) }
        return stored
    }
}
