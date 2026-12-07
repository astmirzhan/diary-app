import Foundation

/// Saving an editor's draft without losing text written to the same file elsewhere
/// (Obsidian, Finder, iCloud, or a second editor in this app).
public enum NoteConflicts {
    /// Saves `draft`, whose editor last loaded or saved `base`, and returns the note now on disk.
    ///
    /// The stored version is read first and compared with `base`:
    /// - same as `base`: the editor saw it, so the draft is saved;
    /// - different (changed outside, by another editor, or a day file that appeared): the disk
    ///   text is kept and the paragraphs typed in the editor (in the draft, not in `base`) that
    ///   the disk does not have are appended. Weight and mood changed in the editor win.
    /// `changedOnDisk` / `wouldOverwrite` from the repository (a change between the read and
    /// the write) take the same merge path once more.
    public static func save(_ draft: Note, base: Note, in repository: NoteRepository) throws -> Note {
        var result = draft
        if let disk = try stored(base, in: repository), !sameContent(disk, base) {
            result = merge(draft: draft, base: base, disk: disk)
        }
        let conflict: NoteStorageError
        do {
            try repository.save(result)
            return result
        } catch let error as NoteStorageError {
            switch error {
            case .changedOnDisk, .wouldOverwrite: conflict = error
            default: throw error
            }
        }
        guard let disk = try stored(base, in: repository) else { throw conflict }
        let merged = merge(draft: draft, base: base, disk: disk)
        try repository.save(merged)
        return merged
    }

    /// The stored version of a note an editor shows without unsaved changes: `base` itself when
    /// nothing changed; for a new day note whose file appeared meanwhile, that file's note.
    public static func diskVersion(of base: Note, in repository: NoteRepository) throws -> Note {
        guard let disk = try stored(base, in: repository), !sameContent(disk, base) else { return base }
        return disk
    }

    /// True when both notes have the same id and would be stored the same way (`created` is
    /// ignored; bodies are compared in their stored form, see `storedBody`).
    public static func sameContent(_ a: Note, _ b: Note) -> Bool {
        a.id == b.id && storedBody(a) == storedBody(b) && a.weight == b.weight && a.mood == b.mood
            && a.extraFrontMatter == b.extraFrontMatter
    }

    /// The body as it reads back after a save: `NoteMarkdown` drops leading and trailing
    /// newlines, so "Morning run.\n" in the editor is stored as "Morning run.".
    public static func storedBody(_ note: Note) -> String {
        NoteMarkdown.decode(NoteMarkdown.encode(note), space: note.space, kind: note.kind)?.body ?? note.body
    }

    /// The note's file as stored now, or nil when it has none yet.
    private static func stored(_ base: Note, in repository: NoteRepository) throws -> Note? {
        if base.kind == .day, let day = base.day {
            let stored = try repository.day(day)
            if stored.id != base.id {
                // Another id: a day file that appeared meanwhile (even an empty one), or no file
                // at all, in which case `day` made a fresh note that cannot be reloaded.
                do {
                    return try repository.reload(stored)
                } catch NoteStorageError.unreadable {
                    return nil
                }
            }
        }
        do {
            return try repository.reload(base)
        } catch NoteStorageError.unreadable {
            return nil
        }
    }

    static func merge(draft: Note, base: Note, disk: Note) -> Note {
        var result = disk
        let baseBody = storedBody(base)
        if storedBody(disk) == baseBody {
            result.body = draft.body
        } else if storedBody(draft) != baseBody {
            let onDisk = Set(paragraphs(disk.body))
            let before = Set(paragraphs(base.body))
            let typed = paragraphs(draft.body).filter { !before.contains($0) && !onDisk.contains($0) }
            if !typed.isEmpty {
                let kept = disk.body.trimmingCharacters(in: .whitespacesAndNewlines)
                result.body = ([kept].filter { !$0.isEmpty } + typed).joined(separator: "\n\n")
            }
        }
        if draft.weight != base.weight { result.weight = draft.weight }
        if draft.mood != base.mood { result.mood = draft.mood }
        return result
    }

    private static func paragraphs(_ text: String) -> [String] {
        StubExtractor.paragraphs(of: text)
    }
}
