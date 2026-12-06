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

        var migrated = 0
        var skipped: [String] = []
        for day in grouped.keys.sorted() {
            let dayEntries = grouped[day] ?? []
            do {
                var note = try repository.day(day)
                if note.body.isEmpty { note.created = dayEntries[0].createdAt }
                var added = 0
                for entry in dayEntries {
                    let text = entry.body.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, !note.body.contains(text) else { continue }
                    note.body = note.body.isEmpty ? text : note.body + "\n\n" + text
                    added += 1
                }
                try repository.save(note)
                migrated += added
            } catch {
                // Never overwrite a day file we could not read.
                skipped.append(day)
            }
        }
        return MigrationReport(migrated: migrated, skippedDays: skipped)
    }
}
