import Foundation

/// Stores notes as Markdown files: Personal `days/YYYY-MM-DD.md`, Knowledge `notes/<uuid>.md`.
public final class FileNoteRepository: NoteRepository, @unchecked Sendable {
    private let paths: SpacePaths
    private let fileManager = FileManager.default

    public init(paths: SpacePaths) {
        self.paths = paths
    }

    public func all(in space: Space) throws -> [Note] {
        let directory = paths.notesDirectory(for: space)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return urls
            .filter { $0.pathExtension == "md" }
            .compactMap { self.load($0, space: space) }
            .sorted { $0.created > $1.created }
    }

    public func day(_ date: String) throws -> Note {
        let url = fileURL(space: .personal, kind: .day, day: date, id: UUID())
        if let note = load(url, space: .personal) { return note }
        return Note(space: .personal, kind: .day, day: date)
    }

    public func save(_ note: Note) throws {
        let url = fileURL(space: note.space, kind: note.kind, day: note.day, id: note.id)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(NoteMarkdown.encode(note).utf8).write(to: url, options: .atomic)
    }

    public func delete(_ note: Note) throws {
        let url = fileURL(space: note.space, kind: note.kind, day: note.day, id: note.id)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    /// Loads one file. A file without an id gets one and is written back once so it stays stable.
    private func load(_ url: URL, space: Space) -> Note? {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              var (note, generated) = NoteMarkdown.decodeReportingID(
                text, space: space, kind: Self.kind(of: url, space: space)
              )
        else { return nil }
        if note.kind == .day, note.day == nil {
            note.day = url.deletingPathExtension().lastPathComponent
            generated = true
        }
        if generated {
            do {
                try save(note)
                let target = fileURL(space: note.space, kind: note.kind, day: note.day, id: note.id)
                if target != url { try fileManager.removeItem(at: url) }
            } catch {
                // Read-only location: still usable, the id just is not persisted.
            }
        }
        return note
    }

    private func fileURL(space: Space, kind: NoteKind, day: String?, id: UUID) -> URL {
        let name = (kind == .day ? day : nil) ?? id.uuidString
        return paths.notesDirectory(for: space).appendingPathComponent("\(name).md")
    }

    /// Personal files named by date are day notes; everything else is a plain note.
    private static func kind(of url: URL, space: Space) -> NoteKind {
        let stem = url.deletingPathExtension().lastPathComponent
        return space == .personal && UUID(uuidString: stem) == nil ? .day : .note
    }
}
