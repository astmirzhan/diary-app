import Foundation

/// Moves the old flat `entries` folder into Personal day notes. The old folder is left untouched.
public enum LegacyMigration {
    /// Returns the number of legacy entries added to day notes.
    @discardableResult
    public static func migrate(legacyEntries: URL, into paths: SpacePaths) throws -> Int {
        guard FileManager.default.fileExists(atPath: legacyEntries.path) else { return 0 }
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
        for (day, dayEntries) in grouped {
            var note = try repository.day(day)
            let isNew = note.body.isEmpty
            if isNew { note.created = dayEntries[0].createdAt }
            for entry in dayEntries {
                let text = entry.body.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, !note.body.contains(text) else { continue }
                note.body = note.body.isEmpty ? text : note.body + "\n\n" + text
                migrated += 1
            }
            try repository.save(note)
        }
        return migrated
    }
}
