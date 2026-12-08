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
    /// The file's bytes differ from what this repository last loaded or saved for that note.
    case changedOnDisk(URL)
}

/// Stores notes as Markdown files: Personal `days/YYYY-MM-DD.md`, Knowledge `notes/<uuid>.md`.
public final class FileNoteRepository: NoteRepository, @unchecked Sendable {
    private let paths: SpacePaths
    private let fileManager = FileManager.default
    private let lock = NSLock()
    /// Where each loaded note lives, so outside files keep their names.
    private var knownURLs: [NoteKey: URL] = [:]
    private var scannedDays: Set<String> = []
    private var renamedDays: [String: URL] = [:]
    /// Id this instance settled on for each file, and the first in-memory date shown for notes
    /// whose `created:` cannot be parsed (so they do not jump around after a save).
    private var knownIDs: [URL: UUID] = [:]
    /// SHA-256 of the bytes last loaded (first time) or saved/reloaded for each note.
    private var contentHashes: [NoteKey: String] = [:]
    private var createdCache: [NoteKey: Date] = [:]

    private struct NoteKey: Hashable {
        var space: Space
        var id: UUID
    }

    public init(paths: SpacePaths) {
        self.paths = paths
    }

    public func all(in space: Space) throws -> [Note] {
        try all(in: space, writeBack: true)
    }

    /// `writeBack: false` never writes a file (missing ids stay unwritten); for background reads
    /// that must not race a save on another thread.
    public func all(in space: Space, writeBack: Bool) throws -> [Note] {
        try resolveAll(in: space, writeBack: writeBack)
            .map(\.note)
            .sorted { $0.created > $1.created }
    }

    /// Reads every file of a space and settles duplicate ids. The owner of a duplicated id is, in
    /// order: the file this instance already mapped to it, the canonical file (`days/<day>.md`,
    /// `notes/<id>.md`), then the shortest file name (lexicographic tiebreak). Every other file,
    /// such as a Finder copy, gets an id derived from its own path.
    private func resolveAll(in space: Space, writeBack: Bool) throws -> [Loaded] {
        let directory = paths.notesDirectory(for: space)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var loaded = urls.compactMap { read($0, space: space) }

        let groups = Dictionary(grouping: loaded.indices, by: { loaded[$0].note.id })
        var taken = Set(groups.keys)
        for id in groups.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let indices = groups[id], indices.count > 1 else { continue }
            let sticky = lock.withLock { knownURLs[NoteKey(space: space, id: id)] }
            func rank(_ index: Int) -> (Int, Int, String) {
                let item = loaded[index]
                let name = item.url.lastPathComponent
                let isSticky = item.url == sticky
                let canonical = name == (space == .personal
                    ? "\(item.note.day ?? "").md" : "\(id.uuidString).md")
                return (isSticky ? 0 : canonical ? 1 : 2, name.count, name)
            }
            let ranked = indices.sorted { rank($0) < rank($1) }
            for index in ranked.dropFirst() {
                var salt = 0
                var newID = stableID(for: loaded[index].url, space: space, salt: salt)
                while taken.contains(newID) {
                    salt += 1
                    newID = stableID(for: loaded[index].url, space: space, salt: salt)
                }
                taken.insert(newID)
                loaded[index].note = loaded[index].note.withID(newID)
                loaded[index].idReplaced = true
            }
        }
        for index in loaded.indices { finish(&loaded[index], writeBack: writeBack) }
        return loaded
    }

    public func day(_ date: String) throws -> Note {
        let url = Self.norm(fileURL(space: .personal, kind: .day, day: date, id: UUID()))
        if try exists(url) {
            guard let item = read(url, space: .personal) else { throw NoteStorageError.unreadable(url) }
            // Fast path: this instance already settled this file's id. Anything else goes through
            // the same resolution as `all(in:)`, so both always agree on who owns an id.
            let settled = lock.withLock {
                knownURLs[NoteKey(space: .personal, id: item.note.id)] == url && knownIDs[url] == item.note.id
            }
            if settled {
                var copy = item
                finish(&copy, writeBack: true)
                return copy.note
            }
            // Other files are resolved in memory only; only the requested day file may be written.
            guard let resolved = try resolveAll(in: .personal, writeBack: false).first(where: { $0.url == url })
            else { throw NoteStorageError.unreadable(url) }
            writeBackIfNeeded(resolved)
            return resolved.note
        }
        // A day file renamed outside the app is still found by its `day:` key. The folder is
        // scanned at most once per date, without writing.
        let (renamedURL, alreadyScanned) = lock.withLock { (renamedDays[date], scannedDays.contains(date)) }
        if let renamedURL, var item = read(renamedURL, space: .personal) {
            finish(&item, writeBack: false)
            return item.note
        }
        if !alreadyScanned {
            let found = try resolveAll(in: .personal, writeBack: false).first { $0.note.day == date }
            lock.withLock {
                if let found { renamedDays[date] = found.url } else { scannedDays.insert(date) }
            }
            if let found { return found.note }
        }
        return Note(space: .personal, kind: .day, day: date)
    }

    public func save(_ note: Note) throws {
        let url = targetURL(for: note)
        if !isKnown(note), try exists(url) { throw NoteStorageError.wouldOverwrite(url) }
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let key = NoteKey(space: note.space, id: note.id)
        if let stored = lock.withLock({ contentHashes[key] }), fileManager.fileExists(atPath: url.path) {
            guard let current = try? Data(contentsOf: url) else { throw NoteStorageError.unreadable(url) }
            if Self.hash(current) != stored { throw NoteStorageError.changedOnDisk(url) }
        }
        let data = Data(NoteMarkdown.encode(note).utf8)
        try data.write(to: url, options: .atomic)
        remember(note, url)
        lock.withLock { contentHashes[key] = Self.hash(data) }
    }

    /// Re-reads the note's file from disk (same id) and takes the disk content as the new baseline
    /// for `changedOnDisk`.
    public func reload(_ note: Note) throws -> Note {
        let key = NoteKey(space: note.space, id: note.id)
        let url = Self.norm(targetURL(for: note))
        guard try exists(url) else { throw NoteStorageError.unreadable(url) }
        guard var item = read(url, space: note.space) else { throw NoteStorageError.unreadable(url) }
        if item.note.id != note.id {
            // Duplicate-id resolution may have given this file another id; keep the caller's identity.
            if let resolved = try resolveAll(in: note.space, writeBack: false).first(where: { $0.url == url }) {
                item = resolved
            }
            item.note = item.note.withID(note.id)
        }
        finish(&item, writeBack: false, advanceHash: true)
        lock.withLock { contentHashes[key] = item.hash }
        return item.note
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public func delete(_ note: Note) throws {
        let url = targetURL(for: note)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        lock.lock()
        knownURLs[NoteKey(space: note.space, id: note.id)] = nil
        contentHashes[NoteKey(space: note.space, id: note.id)] = nil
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

    /// Same file, whatever the path spelling (`/var` vs `/private/var`).
    private static func norm(_ url: URL) -> URL { url.resolvingSymlinksInPath() }

    private func remember(_ note: Note, _ url: URL) {
        lock.lock()
        knownURLs[NoteKey(space: note.space, id: note.id)] = Self.norm(url)
        lock.unlock()
    }

    /// A decoded file, before duplicate ids are resolved and before anything is written.
    private struct Loaded {
        var url: URL
        var note: Note
        var fileCreated: Date
        var idStored: Bool
        var hadFrontMatter: Bool
        var fullyParsed: Bool
        var dayDerived: Bool
        var idReplaced = false
        var hash = ""
    }

    /// Reads and decodes one file without writing. A file without a usable id gets an id derived
    /// from its path and space.
    private func read(_ url: URL, space: Space) -> Loaded? {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let fileCreated = (try? fileManager.attributesOfItem(atPath: url.path)[.creationDate] as? Date)
            ?? Date()
        let stem = url.deletingPathExtension().lastPathComponent
        let looksLikeDay = stem.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
        let decoded = NoteMarkdown.decodeDetailed(
            text, space: space, kind: space == .personal ? .day : .note,
            fallbackID: stableID(for: url, space: space, salt: 0), fallbackCreated: fileCreated
        )
        var note = decoded.note
        var dayDerived = false
        if space == .personal {
            if note.day == nil, looksLikeDay {
                note.day = stem
                dayDerived = true
            }
            note.kind = note.day != nil ? .day : .note
        }
        return Loaded(
            url: Self.norm(url), note: note, fileCreated: fileCreated, idStored: decoded.idStored,
            hadFrontMatter: decoded.hadFrontMatter, fullyParsed: decoded.fullyParsed,
            dayDerived: dayDerived, hash: Self.hash(data)
        )
    }

    /// Remembers the file and, only when its front matter was fully understood and an id or day
    /// had to be added, writes it back once.
    private func finish(_ item: inout Loaded, writeBack: Bool, advanceHash: Bool = false) {
        let key = NoteKey(space: item.note.space, id: item.note.id)
        lock.withLock {
            if item.note.extraFrontMatter["created"] != nil {
                if let cached = createdCache[key] { item.note.created = cached } else { createdCache[key] = item.note.created }
            }
        }
        remember(item.note, item.url)
        lock.withLock {
            knownIDs[item.url] = item.note.id
            if advanceHash || contentHashes[key] == nil { contentHashes[key] = item.hash }
        }
        if writeBack { writeBackIfNeeded(item) }
    }

    private func writeBackIfNeeded(_ item: Loaded) {
        guard item.hadFrontMatter, item.fullyParsed,
              !item.idStored || item.idReplaced || item.dayDerived
        else { return }
        try? save(item.note)
    }

    /// Deterministic UUID (v5-style, SHA-256) of the space and the path relative to the storage root.
    private func stableID(for url: URL, space: Space, salt: Int) -> UUID {
        let rootPath = paths.root.standardizedFileURL.path
        var path = url.standardizedFileURL.path
        if path.hasPrefix(rootPath) { path = String(path.dropFirst(rootPath.count)) }
        let name = "diary-app:\(space.rawValue):\(path)" + (salt == 0 ? "" : ":\(salt)")
        var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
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

private extension Note {
    func withID(_ id: UUID) -> Note {
        Note(
            id: id, space: space, kind: kind, created: created, day: day, body: body,
            weight: weight, mood: mood, extraFrontMatter: extraFrontMatter
        )
    }
}
