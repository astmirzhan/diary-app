import Foundation

/// Stores notes as Markdown files: Personal `days/YYYY-MM-DD.md`, Knowledge `notes/<uuid>.md`.
public final class FileNoteRepository: NoteRepository, @unchecked Sendable {
    private let paths: SpacePaths
    private let fileManager = FileManager.default
    private let lock = NSLock()
    /// Where each loaded note lives, so outside files keep their names.
    private var knownURLs: [UUID: URL] = [:]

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
        let url = targetURL(for: note)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(NoteMarkdown.encode(note).utf8).write(to: url, options: .atomic)
        remember(note.id, url)
    }

    public func delete(_ note: Note) throws {
        let url = targetURL(for: note)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        lock.lock()
        knownURLs[note.id] = nil
        lock.unlock()
    }

    private func targetURL(for note: Note) -> URL {
        lock.lock()
        defer { lock.unlock() }
        return knownURLs[note.id]
            ?? fileURL(space: note.space, kind: note.kind, day: note.day, id: note.id)
    }

    private func remember(_ id: UUID, _ url: URL) {
        lock.lock()
        knownURLs[id] = url
        lock.unlock()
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
        remember(note.id, url)
        if generated {
            do {
                try save(note)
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
