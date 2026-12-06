import Foundation

/// Outcome of a migration run.
public struct MigrationReport: Equatable, Sendable {
    /// Legacy entries added to day notes.
    public var migrated: Int
    /// Days left alone because their day file could not be read safely.
    public var skippedDays: [String]
}

/// Moves the old flat `entries` folder into Personal day notes. The old folder is left untouched.
public enum LegacyMigration {
    /// Returns the number of legacy entries added to day notes.
    @discardableResult
    public static func migrate(legacyEntries: URL, into paths: SpacePaths) throws -> Int {
        try migrateReporting(legacyEntries: legacyEntries, into: paths).migrated
    }

    public static func migrateReporting(legacyEntries: URL, into paths: SpacePaths) throws -> MigrationReport {
        guard FileManager.default.fileExists(atPath: legacyEntries.path) else {
            return MigrationReport(migrated: 0, skippedDays: [])
        }
        let entries = try EntryStore(directory: legacyEntries).load()
            .sorted { $0.createdAt < $1.createdAt }
        let repository = FileNoteRepository(paths: paths)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        var grouped: [String: [DiaryEntry]] = [:]
        for entry in entries {
            grouped[formatter.string(from: entry.createdAt), default: []].append(entry)
        }

        // Outside `.index`, which is derived data and may be wiped for a rebuild.
        let markerURL = paths.directory(for: .personal).appendingPathComponent("migrated-legacy.json")
        let oldMarkerURL = paths.indexDirectory(for: .personal).appendingPathComponent("migrated-legacy.json")
        var done = try loadMarker(markerURL).union(loadMarker(oldMarkerURL))
        var migrated = 0
        var skipped: [String] = []
        for day in grouped.keys.sorted() {
            let dayEntries = grouped[day] ?? []
            do {
                var note = try repository.day(day)
                if note.body.isEmpty { note.created = dayEntries[0].createdAt }
                var added: [UUID] = []
                for entry in dayEntries where !done.contains(entry.id) {
                    let text = entry.body.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    note.body = note.body.isEmpty ? text : note.body + "\n\n" + text
                    added.append(entry.id)
                }
                if !added.isEmpty { try repository.save(note) }
                done.formUnion(added)
                migrated += added.count
                // Saved after every day so an interrupted run never repeats a finished day.
                if !added.isEmpty { try saveMarker(done, to: markerURL) }
            } catch {
                // Never overwrite a day file we could not read.
                skipped.append(day)
            }
        }
        return MigrationReport(migrated: migrated, skippedDays: skipped)
    }

    /// Ids of legacy entries already moved, so a re-run never adds them twice.
    private static func loadMarker(_ url: URL) throws -> Set<UUID> {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return Set(try JSONDecoder().decode([UUID].self, from: Data(contentsOf: url)))
    }

    private static func saveMarker(_ ids: Set<UUID>, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let sorted = ids.sorted { $0.uuidString < $1.uuidString }
        try JSONEncoder().encode(sorted).write(to: url, options: .atomic)
    }
}
