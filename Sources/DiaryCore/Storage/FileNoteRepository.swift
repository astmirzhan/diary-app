import CryptoKit
import Foundation

/// Refusals that protect files the app did not write or could not read.
public enum NoteStorageError: Error, Equatable {
    /// The file exists but could not be read.
    case unreadable(URL)
    /// An iCloud file that is not on this device yet; a download was requested.
    case notDownloaded(URL)
    /// A file exists at the target path and was never loaded by this repository.
    case wouldOverwrite(URL)
}

/// Stores notes as Markdown files: Personal `days/YYYY-MM-DD.md`, Knowledge `notes/<uuid>.md`.
public final class FileNoteRepository: NoteRepository, @unchecked Sendable {
    private let paths: SpacePaths
    private let fileManager = FileManager.default
    private let lock = NSLock()
    /// Where each loaded note lives, so outside files keep their names.
    private var knownURLs: [NoteKey: URL] = [:]

    private struct NoteKey: Hashable {
        var space: Space
        var id: UUID
    }

    public init(paths: SpacePaths) {
        self.paths = paths
    }

    public func all(in space: Space) throws -> [Note] {
        let directory = paths.notesDirectory(for: space)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var claimed = Set<UUID>()
        var notes: [Note] = []
        for url in urls {
            // A Finder copy keeps the same id; the later file gets its own stable id.
            guard let note = load(url, space: space, claimedIDs: claimed) else { continue }
            claimed.insert(note.id)
            notes.append(note)
        }
        return notes.sorted { $0.created > $1.created }
    }

    public func day(_ date: String) throws -> Note {
        let url = fileURL(space: .personal, kind: .day, day: date, id: UUID())
        if try exists(url) {
            guard let note = load(url, space: .personal) else { throw NoteStorageError.unreadable(url) }
            return note
        }
        // A day file renamed outside the app is still found by its `day:` key.
        if let renamed = try all(in: .personal).first(where: { $0.day == date }) { return renamed }
        return Note(space: .personal, kind: .day, day: date)
    }

    public func save(_ note: Note) throws {
        let url = targetURL(for: note)
        if !isKnown(note), try exists(url) { throw NoteStorageError.wouldOverwrite(url) }
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(NoteMarkdown.encode(note).utf8).write(to: url, options: .atomic)
        remember(note, url)
    }

    public func delete(_ note: Note) throws {
        let url = targetURL(for: note)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        lock.lock()
        knownURLs[NoteKey(space: note.space, id: note.id)] = nil
        lock.unlock()
    }

    private func targetURL(for note: Note) -> URL {
        lock.lock()
        defer { lock.unlock() }
        return knownURLs[NoteKey(space: note.space, id: note.id)]
            ?? fileURL(space: note.space, kind: note.kind, day: note.day, id: note.id)
    }

    private func isKnown(_ note: Note) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return knownURLs[NoteKey(space: note.space, id: note.id)] != nil
    }

    /// True when a file is at `url`. Throws `notDownloaded` for an iCloud placeholder or a file
    /// whose content is not local yet (and asks the system to download it).
    private func exists(_ url: URL) throws -> Bool {
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).icloud")
        if fileManager.fileExists(atPath: placeholder.path) {
            try? fileManager.startDownloadingUbiquitousItem(at: url)
            throw NoteStorageError.notDownloaded(url)
        }
        guard fileManager.fileExists(atPath: url.path) else { return false }
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if values?.isUbiquitousItem == true,
           let status = values?.ubiquitousItemDownloadingStatus, status != .current {
            try? fileManager.startDownloadingUbiquitousItem(at: url)
            throw NoteStorageError.notDownloaded(url)
        }
        return true
    }

    private func remember(_ note: Note, _ url: URL) {
        lock.lock()
        knownURLs[NoteKey(space: note.space, id: note.id)] = url
        lock.unlock()
    }

    /// Loads one file. The file is rewritten only when its front matter was fully understood
    /// and it lacked an id or a day; otherwise the id is derived from the path and nothing is written.
    private func load(_ url: URL, space: Space, claimedIDs: Set<UUID> = []) -> Note? {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let created = (try? fileManager.attributesOfItem(atPath: url.path)[.creationDate] as? Date)
            ?? Date()
        let stem = url.deletingPathExtension().lastPathComponent
        let looksLikeDay = stem.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
        let decoded = NoteMarkdown.decodeDetailed(
            text, space: space, kind: space == .personal ? .day : .note,
            fallbackID: stableID(for: url), fallbackCreated: created
        )
        var note = decoded.note
        var idReplaced = false
        if claimedIDs.contains(note.id) {
            note = Note(
                id: stableID(for: url), space: note.space, kind: note.kind, created: note.created,
                day: note.day, body: note.body, weight: note.weight, mood: note.mood,
                extraFrontMatter: note.extraFrontMatter
            )
            idReplaced = true
        }
        var dayDerived = false
        if space == .personal {
            if note.day == nil, looksLikeDay {
                note.day = stem
                dayDerived = true
            }
            note.kind = note.day != nil ? .day : .note
        }
        remember(note, url)
        if decoded.hadFrontMatter, decoded.fullyParsed, !decoded.idStored || idReplaced || dayDerived {
            try? save(note)
        }
        return note
    }

    /// Deterministic UUID (v5-style, SHA-256) of the path relative to the storage root.
    private func stableID(for url: URL) -> UUID {
        let rootPath = paths.root.standardizedFileURL.path
        var path = url.standardizedFileURL.path
        if path.hasPrefix(rootPath) { path = String(path.dropFirst(rootPath.count)) }
        var bytes = Array(SHA256.hash(data: Data(("diary-app:" + path).utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x50
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private func fileURL(space: Space, kind: NoteKind, day: String?, id: UUID) -> URL {
        let name = (kind == .day ? day : nil) ?? id.uuidString
        return paths.notesDirectory(for: space).appendingPathComponent("\(name).md")
    }
}
